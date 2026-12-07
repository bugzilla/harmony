#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

# Comment reactions with comment_reactions_age_limit set must work whether
# or not the LastResolved and RestrictComments extensions are enabled. Run
# this with each of them disabled as well as with both enabled.

use 5.14.0;
use strict;
use warnings;
use lib qw(. lib local/lib/perl5);

BEGIN {
  $ENV{LOG4PERL_CONFIG_FILE}         = 'log4perl-t.conf';
  $ENV{BUGZILLA_DISABLE_HOSTAGE}     = 1;
  $ENV{BUGZILLA_ALLOW_INSECURE_HTTP} = 1;
}

use CGI::Compile;
use Bugzilla;
use Bugzilla::Constants;
use Bugzilla::Bug;
use Bugzilla::Config;
use Bugzilla::Util qw(generate_random_password);
use Bugzilla::WebService::Bug;
use DateTime;
BEGIN { Bugzilla->extensions }

use Test::More;
use Test::Mojo;

Bugzilla->usage_mode(USAGE_MODE_TEST);
Bugzilla->error_mode(ERROR_MODE_DIE);

my $dbh   = Bugzilla->dbh;
my $admin = Bugzilla::User->check({id => 1});
Bugzilla->set_user($admin);

# Set the age limit for this test process only; the params file is not
# changed.
{
  no warnings 'redefine';
  my $read_param_file = \&Bugzilla::Config::read_param_file;
  *Bugzilla::Config::read_param_file = sub {
    my $params = $read_param_file->(@_);
    $params->{use_comment_reactions}       = 1;
    $params->{comment_reactions_age_limit} = 5;
    return $params;
  };
  delete Bugzilla->request_cache->{params};
}

{
  package Test::CommentReactions;
  use parent -norequire, 'Bugzilla::WebService::Bug';
  sub type { return $_[2] }
}

my ($bug_id, $cookie);

END {
  return unless $dbh;
  $dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
  eval {
    $dbh->do('DELETE FROM logincookies WHERE cookie = ?', undef, $cookie)
      if $cookie;
    if ($bug_id) {
      Bugzilla::Bug->new($bug_id)->remove_from_db
        if $dbh->selectrow_array('SELECT 1 FROM bugs WHERE bug_id = ?',
        undef, $bug_id);
      $dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
      $dbh->do(
        "DELETE FROM audit_log WHERE class = 'Bugzilla::Bug' AND object_id = ?",
        undef, $bug_id);
    }
    1;
  } or diag("cleanup: $@");
}

my %enabled = map { (ref($_) || $_) =~ /::(\w+)$/ ? ($1 => 1) : () }
  @{Bugzilla->extensions};
diag('LastResolved extension '
    . ($enabled{LastResolved} ? 'enabled' : 'disabled'));
diag('RestrictComments extension '
    . ($enabled{RestrictComments} ? 'enabled' : 'disabled'));

my $bug = Bugzilla::Bug->create({
  short_desc   => 'A bug for reaction extension tests',
  product      => 'Firefox',
  component    => 'General',
  bug_type     => 'defect',
  bug_severity => 'normal',
  groups       => [],
  op_sys       => 'Unspecified',
  rep_platform => 'Unspecified',
  version      => 'Trunk',
  keywords     => [],
  cc           => [],
  comment      => 'A comment to react to',
  assigned_to  => Bugzilla->localconfig->nobody_user,
});
$bug_id = $bug->id;
my $comment_id = $bug->comments->[0]->id;

# Close the bug 10 days ago. cf_last_resolved exists only if LastResolved
# has been installed at some point.
my $has_field = Bugzilla::Bug->new($bug_id)->can('cf_last_resolved') ? 1 : 0;
diag("cf_last_resolved field available: $has_field");
$dbh->do(
  "UPDATE bugs SET bug_status = 'RESOLVED', resolution = 'FIXED'
          WHERE bug_id = ?", undef, $bug_id
);
if ($has_field) {
  $dbh->do('UPDATE bugs SET cf_last_resolved = ? WHERE bug_id = ?',
    undef,
    DateTime->now->subtract(days => 10)->strftime('%Y-%m-%d %H:%M:%S'),
    $bug_id);
}

# The limit applies only when the closed date is known.
my $limited = $has_field;

my $ws = bless {}, 'Test::CommentReactions';
my $added = eval {
  $ws->update_comment_reactions({comment_id => $comment_id, add => ['+1']});
  1;
};
my $error = $@;
if ($limited) {
  ok(!$added, 'add is refused on a bug closed longer than the age limit');
  like($error, qr/no longer accepts comment reactions/, 'closed error');
}
else {
  ok($added, 'add works when the closed date is unknown') or diag($error);
  ok(eval { $ws->update_comment_reactions(
    {comment_id => $comment_id, remove => ['+1']}); 1 }, 'remove works')
    or diag($@);
}
$dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;

my $t = Test::Mojo->new('Bugzilla::App');

$t->get_ok("/rest/bug/comment/$comment_id/reactions")->status_is(200);

$cookie = generate_random_password(22);
$dbh->do(
  'INSERT INTO logincookies (cookie, userid, lastused) VALUES (?, ?, NOW())',
  undef, $cookie, $admin->id);
$t->ua->on(
  start => sub {
    my ($ua, $tx) = @_;
    $tx->req->cookies(
      {name => 'Bugzilla_login',       value => $admin->id},
      {name => 'Bugzilla_logincookie', value => $cookie},
    );
  }
);

# Bug pages do not render on PostgreSQL with TrackingFlags enabled.
our $TODO;
my $pg_todo
  = $dbh->isa('Bugzilla::DB::Pg')
  ? 'bug 2102568: bug pages do not render on PostgreSQL'
  . ' with TrackingFlags enabled'
  : undef;

$t->get_ok("/show_bug.cgi?id=$bug_id")->status_is(200);
{
  local $TODO = $pg_todo;
  $t->element_exists('#ct-0', 'bug page rendered');
}
SKIP: {
  skip $pg_todo, 1 if $pg_todo;
  if ($limited) {
    $t->element_exists_not('.comment-reactions .anchor',
      'no reaction picker on a bug closed longer than the age limit');
  }
  else {
    $t->element_exists('.comment-reactions .anchor',
      'reaction picker shown when the closed date is unknown');
  }
}

# Reopen the bug so the template also evaluates the restricted commenting
# check, which the age limit check short-circuits above.
$dbh->do(
  "UPDATE bugs SET bug_status = 'NEW', resolution = '' WHERE bug_id = ?",
  undef, $bug_id);
$t->get_ok("/show_bug.cgi?id=$bug_id")->status_is(200);
{
  local $TODO = $pg_todo;
  $t->element_exists('#ct-0', 'open bug page rendered')
    ->element_exists('.comment-reactions .anchor',
    'reaction picker shown on an open bug');
}

done_testing;
