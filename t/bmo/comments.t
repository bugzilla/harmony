#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.
use 5.14.0;
use strict;
use warnings;
use lib qw(. lib local/lib/perl5);
use Test::More;

use Bugzilla;
use Bugzilla::Constants;
use Bugzilla::Bug;
use DateTime;
BEGIN { Bugzilla->extensions }

Bugzilla->usage_mode(USAGE_MODE_TEST);
Bugzilla->error_mode(ERROR_MODE_DIE);

my $user = Bugzilla::User->check({id => 1});
Bugzilla->set_user($user);

my $bug_1 = Bugzilla::Bug->create({
  short_desc => 'A test bug',
  product    => 'Firefox',
  component  => 'General',
  ,
  bug_type     => 'defect',
  bug_severity => 'normal',
  groups       => [],
  op_sys       => 'Unspecified',
  rep_platform => 'Unspecified',
  version      => 'Trunk',
  keywords     => [],
  cc           => [],
  comment      => 'This is a brand new bug',
  assigned_to  => Bugzilla->localconfig->nobody_user,
});
ok($bug_1->id, "got a new bug");

my $urlbase  = Bugzilla->localconfig->urlbase;
my $bug_1_id = $bug_1->id;
my $bug_2    = Bugzilla::Bug->create({
  short_desc => 'A bug that references another bug',
  product    => 'Firefox',
  component  => 'General',
  ,
  bug_type     => 'defect',
  bug_severity => 'normal',
  groups       => [],
  op_sys       => 'Unspecified',
  rep_platform => 'Unspecified',
  version      => 'Trunk',
  keywords     => [],
  cc           => [],
  comment      => "This is related to ${urlbase}show_bug.cgi?id=$bug_1_id",
  assigned_to  => Bugzilla->localconfig->nobody_user,
});

my $bug_2_id = $bug_2->id;

Bugzilla::Template::quoteUrls(
  $bug_2->comments->[0]->body,
  undef, undef, undef,
  sub {
    my $bug_id = $_[0];
    is($bug_id, $bug_1_id, "found Bug $bug_1_id on Bug $bug_2_id");
  }
);

# Comment reactions. The web service methods are called directly; this
# subclass provides type(), which the RPC servers normally supply.
{
  package Test::CommentReactions;
  use parent -norequire, 'Bugzilla::WebService::Bug';
  sub type { return $_[2] }
}

require Bugzilla::WebService::Bug;
my $dbh        = Bugzilla->dbh;
my $params     = Bugzilla->params;
my $ws         = bless {}, 'Test::CommentReactions';
my $comment_id = $bug_1->comments->[0]->id;
my $unpriv     = Bugzilla::User->create({
  login_name    => 'reactions-' . time() . '-' . $$ . '@example.com',
  cryptpassword => '*',
  disabledtext  => '',
});

sub react {
  my ($action, $reaction) = @_;
  return $ws->update_comment_reactions(
    {comment_id => $comment_id, $action => [$reaction]});
}

my $result = react(add => '+1');
is(scalar @{$result->{'+1'} || []}, 1, 'reaction added');
ok(eval { $result = react(add => '+1'); 1 }, 'adding the same reaction twice')
  or diag($@);
is(scalar @{$result->{'+1'} || []}, 1, 'second add is a no-op');
is(
  $dbh->selectrow_array(
    "SELECT COUNT(*) FROM longdescs_reactions
            WHERE comment_id = ? AND reaction = '+1'", undef, $comment_id
  ),
  1,
  'only one row stored'
);
$result = react(remove => '+1');
ok(!$result->{'+1'}, 'reaction removed');

is_deeply(
  Bugzilla::Comment->supported_reaction_names,
  [qw(+1 -1 tada smile sad heart)],
  'reactions are listed in the BMO order'
);
is_deeply(
  [sort keys %{Bugzilla::Comment->supported_reactions}],
  [sort @{Bugzilla::Comment->supported_reaction_names}],
  'every listed reaction has a definition'
);

# Users are listed in the order they reacted (bug 1916637).
Bugzilla->set_user($unpriv);
react(add => 'heart');
Bugzilla->set_user($user);
$result = react(add => 'heart');
is_deeply(
  [map { $_->{name} } @{$result->{heart}}],
  [$unpriv->login, $user->login],
  'users are listed in the order they reacted'
);
react(remove => 'heart');
Bugzilla->set_user($unpriv);
react(remove => 'heart');
Bugzilla->set_user($user);

{
  local $params->{use_comment_reactions} = 0;
  ok(!eval { react(add => '+1'); 1 }, 'reactions disabled by parameter');
  like($@, qr/Comment reactions are not enabled/, 'disabled error message');
}

my $has_last_resolved = $bug_1->can('cf_last_resolved') ? 1 : 0;

SKIP: {
  skip 'cf_last_resolved does not exist (LastResolved never installed)', 4
    unless $has_last_resolved;

  # Close the bug 10 days ago.
  $dbh->do(
    "UPDATE bugs SET bug_status = 'RESOLVED', resolution = 'FIXED',
            cf_last_resolved = ? WHERE bug_id = ?", undef,
    DateTime->now->subtract(days => 10)->strftime('%Y-%m-%d %H:%M:%S'),
    $bug_1->id
  );

  {
    local $params->{comment_reactions_age_limit} = 0;
    ok(eval { react(add => 'tada'); 1 }, 'age limit 0 means no limit')
      or diag($@);
  }
  {
    local $params->{comment_reactions_age_limit} = 30;
    ok(eval { react(remove => 'tada'); 1 },
      'bug closed for less than the age limit accepts reactions')
      or diag($@);
  }
  {
    local $params->{comment_reactions_age_limit} = 5;
    ok(!eval { react(add => 'tada'); 1 },
      'bug closed for longer than the age limit rejects reactions');
    like($@, qr/no longer accepts comment reactions/, 'closed error message');
  }
}

$dbh->do(
  "UPDATE bugs SET bug_status = 'NEW', resolution = '',
          restrict_comments = 1 WHERE bug_id = ?",
  undef, $bug_1->id
);
$dbh->do("UPDATE bugs SET cf_last_resolved = NULL WHERE bug_id = ?",
  undef, $bug_1->id)
  if $has_last_resolved;

Bugzilla->set_user($unpriv);
ok(!eval { react(add => 'smile'); 1 },
  'restricted commenting blocks users outside restrict_comments_group');
like($@, qr/not allowed to react to comments/, 'restricted error message');

{
  # Without the RestrictComments extension the method does not exist.
  no warnings 'redefine';
  local *Bugzilla::Bug::restrict_comments;
  ok(!Bugzilla::Bug->can('restrict_comments'),
    'restrict_comments is gone without RestrictComments');
  ok(eval { react(add => 'smile'); 1 },
    'reactions work with RestrictComments disabled')
    or diag($@);
  ok(eval { react(remove => 'smile'); 1 }, 'clean up reaction')
    or diag($@);
}
Bugzilla->set_user($user);

$dbh->do("UPDATE bugs SET restrict_comments = NULL WHERE bug_id = ?",
  undef, $bug_1->id);

done_testing;
