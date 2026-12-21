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
use Bugzilla::Group;
use Bugzilla::User;
use Bugzilla::Test::Util qw(create_user);
BEGIN { Bugzilla->extensions }

Bugzilla->usage_mode(USAGE_MODE_TEST);
Bugzilla->error_mode(ERROR_MODE_DIE);

my $dbh   = Bugzilla->dbh;
my $admin = Bugzilla::User->check({id => 1});
Bugzilla->set_user($admin);

sub new_bug {
  my (%extra) = @_;
  return Bugzilla::Bug->create({
    short_desc   => 'A bug to test empty assignees',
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
    comment      => 'This is a brand new bug',
    %extra,
  });
}

sub stored_assignee {
  my ($bug) = @_;
  return $dbh->selectrow_array('SELECT assigned_to FROM bugs WHERE bug_id = ?',
    undef, $bug->id);
}

my $suffix = $$ . time();
my $unrelated
  = create_user("unrelated-$suffix\@mozilla.example", '*');

# Schema
ok(!$dbh->bz_column_info('bugs', 'assigned_to')->{NOTNULL},
  'bugs.assigned_to can be NULL');
is($dbh->bz_fk_info('bugs', 'assigned_to')->{TABLE},
  'profiles', 'bugs.assigned_to still references profiles');

# Leaving the assignee out must keep giving the component default.
my $bug = new_bug();
is(stored_assignee($bug), $bug->component_obj->default_assignee->id,
  'no assigned_to on create gives the component default');

# Accessor
$dbh->do('UPDATE bugs SET assigned_to = NULL WHERE bug_id = ?', undef, $bug->id);
$bug = Bugzilla::Bug->new($bug->id);
isa_ok($bug->assigned_to, 'Bugzilla::User', 'empty assignee');
is($bug->assigned_to->id,    0,  'empty assignee has id 0');
is($bug->assigned_to->login, '', 'empty assignee has no login');

my $invalid = Bugzilla::Bug->new(999_999_999);
ok($invalid->{error}, 'got an invalid bug');
is($invalid->assigned_to->id, 0, 'invalid bug has an empty assignee');

# A private bug without an assignee must not treat a logged-out user, whose
# id is 0, as its assignee.
my $group = Bugzilla::Group->check({name => 'core-security'});
$dbh->do('INSERT INTO bug_group_map (bug_id, group_id) VALUES (?, ?)',
  undef, $bug->id, $group->id);

ok(Bugzilla::User->new($admin->id)->can_see_bug($bug->id),
  'admin can see the private bug');

foreach my $test (
  ['logged-out user', sub { Bugzilla::User->new() }],
  ['unrelated user',  sub { Bugzilla::User->new($unrelated->id) }],
  )
{
  my ($name, $get_user) = @$test;
  my $user = $get_user->();
  ok(!$user->can_see_bug($bug->id), "$name cannot see the private bug");

  Bugzilla->set_user($user);
  my $fresh_bug = Bugzilla::Bug->new($bug->id);
  ok(!$fresh_bug->user->{canedit}, "$name does not get canedit");
  ok(!$fresh_bug->check_can_change_field('short_desc', 'old', 'new'),
    "$name cannot change the summary");
  ok(!$fresh_bug->check_can_change_field('assigned_to', 0, 1),
    "$name cannot change the assignee");
}

# The real assignee keeps their access.
$dbh->do('UPDATE bugs SET assigned_to = ? WHERE bug_id = ?',
  undef, $unrelated->id, $bug->id);
my $assignee = Bugzilla::User->new($unrelated->id);
ok($assignee->can_see_bug($bug->id), 'assignee can see the private bug');
Bugzilla->set_user($assignee);
ok(Bugzilla::Bug->new($bug->id)->user->{canedit}, 'assignee gets canedit');
ok(Bugzilla::Bug->new($bug->id)->check_can_change_field('short_desc', 'old', 'new'),
  'assignee can change the summary');

done_testing;
