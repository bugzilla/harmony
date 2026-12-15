#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.
use strict;
use warnings;
use 5.14.0;
use lib qw( . lib local/lib/perl5 );

BEGIN {
  $ENV{LOG4PERL_CONFIG_FILE}     = 'log4perl-t.conf';
  $ENV{BUGZILLA_DISABLE_HOSTAGE} = 1;
}

# Load this before any Bugzilla module, so that error pages end the request
# instead of the test.
use CGI::Compile;

use Bugzilla::Test::MockDB;

# MockDB resets urlbase to a default without a path; use one whose basepath
# is "/", like a real installation.
BEGIN {
  $ENV{BMO_urlbase} = 'http://bmo.test/';
  delete Bugzilla->process_cache->{localconfig};
}

use Bugzilla::Test::MockParams (mail_delivery_method => 'None');
use Bugzilla::Test::Util qw(create_user create_bug);

use Test2::V0;
use Test2::Tools::Mock qw(mock);
use Test::Mojo;

use Bugzilla;
use Bugzilla::BugMail;
use Bugzilla::Field;
use Bugzilla::Group;
use Bugzilla::Template;
use Bugzilla::Token qw(issue_hash_token issue_session_token);

my $urlbase  = Bugzilla->localconfig->urlbase;
my $password = 'Correct-Horse-Battery-Staple-42';

my $creator = create_user('creator@bmo.test', $password);
my $viewer  = create_user('viewer@bmo.test',  $password);
Bugzilla->set_user($creator);

# Use values that exist in the mock database's field lists.
my %bug_fields = (
  (
    map { $_ => Bugzilla::Field->new({name => $_})->legal_values->[0]->name }
      qw(bug_type op_sys rep_platform priority)
  ),
  assigned_to => Bugzilla->localconfig->nobody_user,
);

my $public_bug = create_bug(
  short_desc => 'Public summary alpha',
  comment    => 'public',
  %bug_fields,
);
my $other_bug = create_bug(
  short_desc => 'Public summary bravo',
  comment    => 'other',
  %bug_fields,
);
my $restricted_bug = create_bug(
  short_desc => 'Restricted summary charlie',
  comment    => 'restricted',
  %bug_fields,
);

my $group = Bugzilla::Group->create({
  name        => 'bug-url-restricted',
  description => 'Restricted for t/bug-url.t',
  isbuggroup  => 1,
});
Bugzilla->dbh->do('INSERT INTO bug_group_map (bug_id, group_id) VALUES (?, ?)',
  undef, $restricted_bug->id, $group->id);

my ($public_id, $other_id, $restricted_id)
  = ($public_bug->id, $other_bug->id, $restricted_bug->id);
my $missing_id = $restricted_id + 1000;

# Loading the app also creates the CGI handler subs.
my $anon   = Test::Mojo->new('Bugzilla::App');
my $logged = Test::Mojo->new($anon->app);

# Count requests that reach the show_bug.cgi handler.
my $show_bug_calls = 0;
my $mock_cgi       = mock 'Bugzilla::App::CGI' => (
  around => [
    show_bug_cgi => sub {
      my $orig = shift;
      $show_bug_calls++;
      return $orig->(@_);
    }
  ]
);

$logged->post_ok(
  '/login' => {Referer => $urlbase} => form => {
    Bugzilla_login    => $viewer->login,
    Bugzilla_password => $password,
    GoAheadAndLogIn   => 1,
  }
)->status_is(200);
ok($logged->ua->cookie_jar->find(Mojo::URL->new($urlbase)),
  'viewer has a login cookie');
$logged->get_ok('/home' => {Referer => $urlbase})
  ->content_like(qr/viewer(?:\@|&#64;)bmo\.test/, 'viewer is logged in');

sub fetch {
  my ($t, $path) = @_;
  $t->get_ok($path => {Referer => $urlbase});
  my $res   = $t->tx->res;
  my $title = $res->dom->at('title');
  return {
    status => $res->code,
    title  => $title ? $title->text : '',
    body   => $res->body,
  };
}

# 1. /bug/N and /show_bug.cgi?id=N give the same result.
my @parity = (
  ['anonymous, public bug',                $anon,   $public_id,     1],
  ['logged in, public bug',                $logged, $public_id,     1],
  ['anonymous, restricted bug',            $anon,   $restricted_id, 0],
  ['logged in without access, restricted', $logged, $restricted_id, 0],
  ['nonexistent bug',                      $anon,   $missing_id,    0],
);
foreach my $case (@parity) {
  my ($name, $t, $id, $visible) = @$case;
  my $summary = $id == $missing_id ? undef : Bugzilla::Bug->new($id)->short_desc;

  my $calls_before = $show_bug_calls;
  my $via_route    = fetch($t, "/bug/$id");
  is($show_bug_calls, $calls_before + 1, "$name: /bug/$id reaches show_bug.cgi");
  my $via_cgi = fetch($t, "/show_bug.cgi?id=$id");

  is($via_route->{status}, $via_cgi->{status}, "$name: same status");
  is($via_route->{title},  $via_cgi->{title},  "$name: same page title");
  if ($visible) {
    like($via_route->{title}, qr/^\Q$id\E\b/,   "$name: shows bug $id");
    like($via_route->{body},  qr/\Q$summary\E/, "$name: summary shown");
  }
  elsif (defined $summary) {
    unlike($via_route->{body}, qr/\Q$summary\E/, "$name: summary not shown");
    unlike($via_cgi->{body},   qr/\Q$summary\E/, "$name: summary not shown (cgi)");
  }
}

# Redirects after a form submission go to bug/N.
my $editor = Test::Mojo->new($anon->app);
$editor->post_ok(
  '/login' => {Referer => $urlbase} => form => {
    Bugzilla_login    => $creator->login,
    Bugzilla_password => $password,
    GoAheadAndLogIn   => 1,
  }
)->status_is(200);

sub location_is_bug {
  my ($t, $id, $name) = @_;
  $t->status_is(302, "$name: redirects");
  like(
    $t->tx->res->headers->location,
    qr{^(?:https?://[^/]+)?/bug/\Q$id\E$},
    "$name: Location is /bug/$id"
  );
}

sub post_comment {
  Bugzilla->set_user($creator);
  my $bug = Bugzilla::Bug->new($public_id);
  $editor->post_ok(
    '/process_bug.cgi' => {Referer => $urlbase} => form => {
      id       => $public_id,
      delta_ts => $bug->delta_ts,
      token    => issue_hash_token([$public_id, $bug->delta_ts]),
      comment  => 'A comment from t/bug-url.t',
    }
  );
}

# With "next bug" and no bug list there is no bug id: unchanged.
post_comment();
$editor->status_is(302, 'process_bug.cgi without a next bug: redirects');
like(
  $editor->tx->res->headers->location,
  qr{^(?:https?://[^/]+)?/show_bug\.cgi$},
  'process_bug.cgi without a next bug: Location is /show_bug.cgi'
);

Bugzilla::User->new($creator->id)->settings->{post_bug_submit_action}
  ->set('same_bug');
post_comment();
location_is_bug($editor, $public_id, 'process_bug.cgi');

Bugzilla->set_user($creator);
$editor->post_ok(
  '/post_bug.cgi' => {Referer => $urlbase} => form => {
    product      => 'Firefox',
    component    => 'General',
    version      => 'unspecified',
    short_desc   => 'Filed by t/bug-url.t',
    comment      => 'new bug',
    bug_type     => $bug_fields{bug_type},
    op_sys       => $bug_fields{op_sys},
    rep_platform => $bug_fields{rep_platform},
    priority     => $bug_fields{priority},
    bug_severity => 'normal',
    token        => scalar issue_session_token('create_bug'),
  }
);
my ($new_id) = ($editor->tx->res->headers->location // '') =~ m{/bug/(\d+)$};
location_is_bug($editor, $new_id // 'NEW', 'post_bug.cgi');

Bugzilla->set_user($creator);
$editor->post_ok(
  '/attachment.cgi' => {Referer => $urlbase} => form => {
    action            => 'insert',
    bugid             => $public_id,
    description       => 'Attached by t/bug-url.t',
    data              => {content => 'attachment body', filename => 'a.txt'},
    contenttypemethod => 'manual',
    contenttypeentry  => 'text/plain',
    token             => scalar issue_session_token('create_attachment'),
  }
);
location_is_bug($editor, $public_id, 'attachment.cgi insert');

# The Documentation link on a bug page resolves against basepath, not /bug/.
$anon->get_ok("/bug/$public_id" => {Referer => $urlbase})->status_is(200);
my $docs_link
  = $anon->tx->res->dom->find('a')->first(sub { $_->text eq 'Documentation' });
ok($docs_link, 'bug page has a Documentation link');
is($docs_link && $docs_link->attr('href'),
  '/docs/en/html/', 'Documentation link starts at basepath');

# 2. The id in the path wins over an id in the query string.
my $other_summary = $other_bug->short_desc;
my $mixed         = fetch($anon, "/bug/$public_id?id=$other_id");
like($mixed->{title}, qr/^\Q$public_id\E\b/, '/bug/N?id=M shows N');
unlike($mixed->{body}, qr/\Q$other_summary\E/, '/bug/N?id=M does not show M');

my $restricted_summary = $restricted_bug->short_desc;
foreach my $case (['anonymous', $anon], ['logged in without access', $logged]) {
  my ($name, $t) = @$case;
  my $multi = fetch($t, "/bug/$public_id?id=$restricted_id&format=multiple");
  unlike($multi->{body}, qr/\Q$restricted_summary\E/,
    "$name: format=multiple does not show a bug the user cannot see");
}

# An invalid id in the multi-bug view must not link to a bug/ URL that 404s.
$anon->get_ok(
  "/show_bug.cgi?format=multiple&id=$public_id&id=abc" => {Referer => $urlbase})
  ->status_is(200);
my @multi_hrefs = $anon->tx->res->dom->find('h1 a')->map(attr => 'href')->each;
ok(
  (grep { $_ eq "/bug/$public_id" } @multi_hrefs),
  'format=multiple links the valid id to bug/N'
);
is([grep { m{/bug/} && !m{/bug/[0-9]+(?:[?#]|$)} } @multi_hrefs],
  [], 'format=multiple has no bug/ link for the invalid id');

# 3. Non-numeric ids do not reach show_bug.cgi.
foreach my $path ('/bug/abc', "/bug/${public_id}abc", '/bug/') {
  my $calls_before = $show_bug_calls;
  $anon->get_ok($path)->status_is(404);
  is($show_bug_calls, $calls_before, "$path does not reach show_bug.cgi");
}

# 4. robots.txt allows /bug/ and mirrors the show_bug.cgi exclusions.
$anon->get_ok('/robots.txt')
  ->status_is(200)
  ->content_like(qr{^Allow: /bug/$}m)
  ->content_like(qr{^Disallow: /bug/\*ctype=\*$}m)
  ->content_like(qr{^Disallow: /bug/\*format=multiple\*$}m)
  ->content_like(qr{^Allow: /show_bug\.cgi$}m);

# 5. Comment linkification treats both URL forms alike.
foreach my $case (['visible', $public_bug], ['not visible', $restricted_bug]) {
  my ($name, $bug) = @$case;
  my $id = $bug->id;
  my %output;
  foreach my $form ("bug/$id", "show_bug.cgi?id=$id") {
    my $url = "$urlbase$form";
    my @calls;
    my $func
      = sub { push @calls, [@_]; return Bugzilla::Template::get_bug_link(@_) };
    Bugzilla->set_user($viewer);
    my $html = Bugzilla::Template::quoteUrls("See $url here", undef, undef, $viewer,
      $func);
    is(scalar @calls, 1,   "$name, $form: goes through bug_link_func");
    is($calls[0][0],  $id, "$name, $form: bug_link_func gets bug id");
    like($html, qr/class="bz_bug_link/, "$name, $form: rendered as a bug link");

    if ($name eq 'visible') {
      like($html, qr/\Q${\ $bug->short_desc }\E/, "$name, $form: summary in title");
    }
    else {
      unlike($html, qr/\Q${\ $bug->short_desc }\E/, "$name, $form: no summary leak");
    }

    # The link text is the URL as written; compare the rest.
    (my $normalized = $html) =~ s/>\Q$url\E</>URL</;
    $output{$form} = $normalized;
  }
  is(
    $output{"bug/$id"},
    $output{"show_bug.cgi?id=$id"},
    "$name: both URL forms give identical output"
  );
}

# See Also accepts a local bug/N URL and stores it in the show_bug.cgi form.
Bugzilla->set_user($creator);
my $see_also_bug = Bugzilla::Bug->new($public_id);
$see_also_bug->add_see_also("${urlbase}bug/$other_id");
$see_also_bug->update;
is(
  [map { $_->name } @{Bugzilla::Bug->new($public_id)->see_also}],
  ["${urlbase}show_bug.cgi?id=$other_id"],
  'See Also bug/N is stored in the show_bug.cgi form'
);
is(
  [
    Bugzilla::BugMail::_parse_see_also(
      "${urlbase}bug/$other_id", "${urlbase}show_bug.cgi?id=$public_id",
      'http://example.test/bug/7'
    )
  ],
  [$other_id, $public_id],
  'bugmail See Also parsing accepts both local URL forms'
);

done_testing;
