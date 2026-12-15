# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

##########################################
# Test for xmlrpc call to Bug.comments() #
##########################################

use strict;
use warnings;
use lib qw(lib ../../lib ../../local/lib/perl5);
use DateTime;
use QA::Util;
use QA::Tests qw(STANDARD_BUG_TESTS PRIVATE_BUG_USER);
use Test::More tests => 406;
my ($config, @clients) = get_rpc_clients();

# These gets populated when we call Bug.add_comment.
our $creation_time;
our %comments = (
  public_comment_public_bug   => 0,
  public_comment_private_bug  => 0,
  private_comment_public_bug  => 0,
  private_comment_private_bug => 0,
);

sub test_comments {
  my ($comments_returned, $call, $t, $rpc) = @_;

  my $comment = $comments_returned->[0];
  ok($comment->{bug_id}, "bug_id exists");

  # FIXME: At some point we should test attachment_id here.

  if ($t->{args}->{comment_ids}) {
    my $expected_id = $t->{args}->{comment_ids}->[0];
    is($comment->{id}, $expected_id, "comment id is correct");

    my %reverse_map   = reverse %comments;
    my $expected_text = $reverse_map{$expected_id};
    is($comment->{text}, $expected_text, "comment has the correct text");

    my $priv_login = $rpc->bz_config->{PRIVATE_BUG_USER . '_user_login'};
    is($comment->{creator}, $priv_login, "comment creator is correct");


    my $creation_day;
    if ($rpc->isa('QA::RPC::XMLRPC')) {
      $creation_day = $creation_time->ymd('');
    }
    else {
      $creation_day = $creation_time->ymd;
    }
    like(
      $comment->{time},
      qr/^\Q${creation_day}\ET\d\d:\d\d:\d\d/a,
      "comment time has the right format"
    );
  }
  else {
    foreach my $field (qw(id text creator time)) {
      ok(defined $comment->{$field}, "$field is defined");
    }
  }
}

################
# Bug ID Tests #
################

sub post_bug_success {
  my ($call, $t) = @_;
  my @bugs = values %{$call->result->{bugs}};
  is(scalar @bugs, 1, "Got exactly one bug");
  my @comments = map { @{$_->{comments}} } @bugs;
  test_comments(\@comments, @_);
}

foreach my $rpc (@clients) {
  $rpc->bz_run_tests(
    tests        => STANDARD_BUG_TESTS,
    method       => 'Bug.comments',
    post_success => \&post_bug_success
  );
}

####################
# Comment ID Tests #
####################

# First, create comments using add_comment.
my @add_comment_tests;
foreach my $key (keys %comments) {
  $key =~ /^([a-z]+)_comment_(\w+)$/;
  my $is_private = ($1 eq 'private' ? 1 : 0);
  my $bug_alias = $2;
  push(
    @add_comment_tests,
    {
      args => {id => $bug_alias, comment => $key, private => $is_private},
      test => "Add comment: $key",
      user => PRIVATE_BUG_USER
    }
  );
}

# Set the comment id for each comment that we add, so we can test getting
# them back, later.
sub post_add {
  my ($call, $t) = @_;
  my $key = $t->{args}->{comment};
  $comments{$key} = $call->result->{id};
}

$creation_time = DateTime->now();

# We only need to create these comments once, with one of the interfaces.
$clients[0]->bz_run_tests(
  tests        => \@add_comment_tests,
  method       => 'Bug.add_comment',
  post_success => \&post_add
);

# Now check access on each private and public comment

my @comment_tests = (

  # Logged-out user
  {
    args => {comment_ids => [$comments{'public_comment_public_bug'}]},
    test => 'Logged-out user can access public comment on public bug by id',
  },
  {
    args  => {comment_ids => [$comments{'private_comment_public_bug'}]},
    test  => 'Logged-out user cannot access private comment on public bug',
    error => 'is private',
  },
  {
    args  => {comment_ids => [$comments{'public_comment_private_bug'}]},
    test  => 'Logged-out user cannot access comments by id on private bug',
    error => 'You are not authorized to access',
  },
  {
    args  => {comment_ids => [$comments{'private_comment_private_bug'}]},
    test  => 'Logged-out user cannot access private comment on private bug',
    error => 'You are not authorized to access',
  },

  # Logged-in, unprivileged user.
  {
    user => 'unprivileged',
    args => {comment_ids => [$comments{'public_comment_public_bug'}]},
    test => 'Logged-in user can see a public comment on a public bug by id',
  },
  {
    user  => 'unprivileged',
    args  => {comment_ids => [$comments{'private_comment_public_bug'}]},
    test  => 'Logged-in user cannot access private comment on public bug',
    error => 'is private',
  },
  {
    user  => 'unprivileged',
    args  => {comment_ids => [$comments{'public_comment_private_bug'}]},
    test  => 'Logged-in user cannot access comments by id on private bug',
    error => "You are not authorized to access",
  },
  {
    user  => 'unprivileged',
    args  => {comment_ids => [$comments{'private_comment_private_bug'}]},
    test  => 'Logged-in user cannot access private comment on private bug',
    error => "You are not authorized to access",
  },

  # User who can see private bugs and private comments
  {
    user => PRIVATE_BUG_USER,
    args => {comment_ids => [$comments{'private_comment_public_bug'}]},
    test => PRIVATE_BUG_USER . ' can see private comment on public bug',
  },
  {
    user => PRIVATE_BUG_USER,
    args => {comment_ids => [$comments{'private_comment_private_bug'}]},
    test => PRIVATE_BUG_USER . ' can see private comment on private bug',
  },
);

sub post_comments {
  my ($call) = @_;
  my @comments = values %{$call->result->{comments}};
  is(scalar @comments, 1, "Got exactly one comment");
  test_comments(\@comments, @_);
}

foreach my $rpc (@clients) {
  $rpc->bz_run_tests(
    tests        => \@comment_tests,
    method       => 'Bug.comments',
    post_success => \&post_comments
  );
}

##############################
# Comment Reaction Tests     #
##############################

my $reaction_comment = $comments{'public_comment_public_bug'};
my $private_comment  = $comments{'private_comment_public_bug'};
my $admin_login      = $config->{admin_user_login};
my $editbugs_login   = $config->{editbugs_user_login};

# Each entry maps a reaction to the logins expected to have reacted with it.
sub check_reactions {
  my ($result, $expected, $rpc) = @_;
  is_deeply(
    [sort keys %$result],
    [sort keys %$expected],
    $rpc->TYPE . ': got the expected reactions'
  );
  foreach my $reaction (sort keys %$expected) {
    is_deeply(
      [sort map { $_->{name} } @{$result->{$reaction} || []}],
      [sort @{$expected->{$reaction}}],
      $rpc->TYPE . ": users who reacted with $reaction"
    );
  }
}

my @update_reaction_tests = (
  {
    args  => {comment_id => $reaction_comment, add => ['+1']},
    test  => 'Logged-out user cannot add a reaction',
    error => 'You must log in',
  },
  {
    user     => 'admin',
    args     => {comment_id => $reaction_comment, add => ['+1', 'tada']},
    test     => 'Add two reactions',
    expected => {'+1' => [$admin_login], 'tada' => [$admin_login]},
  },
  {
    user     => 'admin',
    args     => {comment_id => $reaction_comment, add => ['+1']},
    test     => 'Adding the same reaction twice is ignored',
    expected => {'+1' => [$admin_login], 'tada' => [$admin_login]},
  },
  {
    user  => 'admin',
    args  => {comment_id => $reaction_comment, add => ['happy']},
    test  => 'An unsupported reaction is rejected',
    error => 'The comment reaction "happy" is not supported',
  },
  {
    user     => 'admin',
    args     => {comment_id => $reaction_comment, remove => ['+1']},
    test     => 'Remove a reaction',
    expected => {'tada' => [$admin_login]},
  },
  {
    user  => 'unprivileged',
    args  => {comment_id => $private_comment, add => ['+1']},
    test  => 'Logged-in user cannot react to a private comment',
    error => 'is private',
  },
);

sub post_reactions {
  my ($call, $t, $rpc) = @_;
  check_reactions($call->result, $t->{expected}, $rpc) if $t->{expected};
}

# Reactions are stored per user, so update them with one interface only.
$clients[0]->bz_run_tests(
  tests        => \@update_reaction_tests,
  method       => 'Bug.update_comment_reactions',
  post_success => \&post_reactions
);

my @get_reaction_tests = (
  {
    args     => {comment_id => $reaction_comment},
    test     => 'Logged-out user can get reactions on a public comment',
    expected => {'tada' => [$admin_login]},
  },
  {
    user  => 'unprivileged',
    args  => {comment_id => $private_comment},
    test  => 'Logged-in user cannot get reactions on a private comment',
    error => 'is private',
  },
);

# Bug.get_comment_reactions is not a READ_ONLY method, so JSON-RPC over GET
# refuses it. Use the XML-RPC and JSON-RPC POST clients only.
foreach my $rpc (@clients[0, 1]) {
  $rpc->bz_run_tests(
    tests        => \@get_reaction_tests,
    method       => 'Bug.get_comment_reactions',
    post_success => \&post_reactions
  );
}

# Bug.comments returns the reaction counts.
foreach my $rpc (@clients) {
  my $call = $rpc->bz_call_success('Bug.comments',
    {comment_ids => [$reaction_comment]});
  is_deeply(
    $call->result->{comments}->{$reaction_comment}->{reactions},
    {'tada' => 1},
    $rpc->TYPE . ': Bug.comments returns reaction counts'
  );
}

# Restricted commenting: only members of restrict_comments_group may react.
my $rpc = $clients[0];
$rpc->bz_log_in('admin');
$rpc->bz_call_success('Bug.update',
  {ids => ['public_bug'], restrict_comments => 1},
  'Restrict commenting on public_bug');
$rpc->bz_call_success('User.logout');

$rpc->bz_run_tests(
  tests => [
    {
      user  => 'unprivileged',
      args  => {comment_id => $reaction_comment, add => ['-1']},
      test  => 'User outside restrict_comments_group cannot react',
      error => 'You are not allowed to react to comments',
    },
    {
      user     => 'editbugs',
      args     => {comment_id => $reaction_comment, add => ['-1']},
      test     => 'User in restrict_comments_group can react',
      expected => {'-1' => [$editbugs_login], 'tada' => [$admin_login]},
    },
    {
      user     => 'editbugs',
      args     => {comment_id => $reaction_comment, remove => ['-1']},
      test     => 'User in restrict_comments_group can remove a reaction',
      expected => {'tada' => [$admin_login]},
    },
  ],
  method       => 'Bug.update_comment_reactions',
  post_success => \&post_reactions
);

$rpc->bz_log_in('admin');
$rpc->bz_call_success('Bug.update',
  {ids => ['public_bug'], restrict_comments => 0},
  'Allow commenting on public_bug again');
$rpc->bz_call_success('Bug.update_comment_reactions',
  {comment_id => $reaction_comment, remove => ['tada']},
  'Remove the remaining test reaction');
$rpc->bz_call_success('User.logout');
