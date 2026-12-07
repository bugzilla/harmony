#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

# Deleting a user or a bug must not be blocked by comment reactions.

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
use Bugzilla::Comment;
use Bugzilla::Config;
use Bugzilla::Token qw(issue_session_token);
use Bugzilla::Util qw(generate_random_password);
BEGIN { Bugzilla->extensions }

use Test::More;
use Test::Mojo;

Bugzilla->usage_mode(USAGE_MODE_TEST);
Bugzilla->error_mode(ERROR_MODE_DIE);

my $dbh   = Bugzilla->dbh;
my $admin = Bugzilla::User->check({id => 1});
Bugzilla->set_user($admin);

# editusers.cgi refuses to delete users unless allowuserdeletion is on.
# Turn it on for this test process only; the params file is not changed.
{
  no warnings 'redefine';
  my $read_param_file = \&Bugzilla::Config::read_param_file;
  *Bugzilla::Config::read_param_file = sub {
    my $params = $read_param_file->(@_);
    $params->{allowuserdeletion} = 1;
    return $params;
  };
  delete Bugzilla->request_cache->{params};
}

# Everything the test creates, so that cleanup() can remove it even when a
# step fails or the test dies part way through.
my (%user_ids, $bug_id, $cookie, $token);

END { cleanup() }

sub cleanup {
  return unless $dbh;
  my @errors;
  my $run = sub {
    my ($sql, @bind) = @_;
    eval { $dbh->do($sql, undef, @bind); 1 } or push @errors, $@;
  };

  $dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
  $run->('DELETE FROM logincookies WHERE cookie = ?', $cookie) if $cookie;
  $run->('DELETE FROM tokens WHERE token = ?',        $token)  if $token;

  # Without this the bug cannot be removed if user deletion regressed and
  # left reactions behind.
  foreach my $id (sort keys %user_ids) {
    $run->('DELETE FROM longdescs_reactions WHERE user_id = ?', $id);
  }

  if ($bug_id) {
    if ($dbh->selectrow_array('SELECT 1 FROM bugs WHERE bug_id = ?',
      undef, $bug_id))
    {
      eval { Bugzilla::Bug->new($bug_id)->remove_from_db; 1 }
        or push @errors, $@;
      $dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
    }
    $run->(
      "DELETE FROM audit_log WHERE class = 'Bugzilla::Bug' AND object_id = ?",
      $bug_id);
  }

  foreach my $id (sort keys %user_ids) {
    $run->('DELETE FROM tokens WHERE userid = ?',               $id);
    $run->('DELETE FROM logincookies WHERE userid = ?',         $id);
    $run->('DELETE FROM email_setting WHERE user_id = ?',       $id);
    $run->('DELETE FROM profile_setting WHERE user_id = ?',     $id);
    $run->('DELETE FROM user_group_map WHERE user_id = ?',      $id);
    $run->('DELETE FROM profiles_activity WHERE userid = ? OR who = ?',
      $id, $id);
    $run->('DELETE FROM profiles WHERE userid = ?', $id);
    $run->(
      "DELETE FROM audit_log WHERE class = 'Bugzilla::User' AND object_id = ?",
      $id);
  }

  diag("cleanup: $_") foreach @errors;
}

sub new_user {
  my $user = Bugzilla::User->create({
    login_name    => 'reactions-delete-' . generate_random_password(8) . '@example.com',
    cryptpassword => '*',
    disabledtext  => '',
  });
  $user_ids{$user->id} = 1;
  return $user;
}

sub new_bug {
  my $bug = Bugzilla::Bug->create({
    short_desc   => 'A bug for reaction deletion tests',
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
  return $bug;
}

sub react {
  my ($user, $comment_id) = @_;
  Bugzilla->set_user($user);
  Bugzilla::Comment->new($comment_id)->add_reaction('+1');
  Bugzilla->set_user($admin);
}

sub count_reactions {
  my ($column, $id) = @_;
  return $dbh->selectrow_array(
    "SELECT COUNT(*) FROM longdescs_reactions WHERE $column = ?",
    undef, $id);
}

my $bug        = new_bug();
my $comment_id = $bug->comments->[0]->id;

# Bugzilla::User->remove_from_db
my $user = new_user();
react($user, $comment_id);
is(count_reactions(user_id => $user->id), 1, 'user has a reaction');
ok(eval { $user->remove_from_db; 1 }, 'Bugzilla::User->remove_from_db')
  or diag($@);
$dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
is(count_reactions(user_id => $user->id), 0, 'reaction removed with user');

# editusers.cgi?action=delete
$user = new_user();
react($user, $comment_id);
is(count_reactions(user_id => $user->id), 1, 'user has a reaction');

$cookie = generate_random_password(22);
$dbh->do(
  'INSERT INTO logincookies (cookie, userid, lastused) VALUES (?, ?, NOW())',
  undef, $cookie, $admin->id);
$token = issue_session_token('delete_user');

my $t = Test::Mojo->new('Bugzilla::App');
$t->ua->on(
  start => sub {
    my ($ua, $tx) = @_;
    $tx->req->cookies(
      {name => 'Bugzilla_login',       value => $admin->id},
      {name => 'Bugzilla_logincookie', value => $cookie},
    );
  }
);
$t->post_ok('/editusers.cgi' =>
    form => {action => 'delete', userid => $user->id, token => $token})
  ->status_is(200);
ok(
  !$dbh->selectrow_array(
    'SELECT 1 FROM profiles WHERE userid = ?', undef, $user->id),
  'editusers.cgi deleted the user'
) or diag('editusers.cgi returned ' . $t->tx->res->code);
is(count_reactions(user_id => $user->id), 0, 'reaction removed with user');

# Bugzilla::Bug->remove_from_db
$user = new_user();
react($user, $comment_id);
is(count_reactions(comment_id => $comment_id), 1, 'comment has a reaction');
ok(eval { $bug->remove_from_db; 1 }, 'Bugzilla::Bug->remove_from_db')
  or diag($@);
is(count_reactions(comment_id => $comment_id), 0,
  'reaction removed with bug');

done_testing;
