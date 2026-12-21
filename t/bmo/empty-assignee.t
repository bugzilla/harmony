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
use Bugzilla::CGI;
use Bugzilla::Group;
use Bugzilla::Search;
use Bugzilla::Search::Quicksearch;
use Bugzilla::User;
use Bugzilla::Test::Util qw(create_user);
BEGIN { Bugzilla->extensions }

Bugzilla->usage_mode(USAGE_MODE_TEST);
Bugzilla->error_mode(ERROR_MODE_DIE);

my $dbh   = Bugzilla->dbh;
my $admin = Bugzilla::User->check({id => 1});
Bugzilla->set_user($admin);

my @bug_ids;

sub new_bug {
  my (%extra) = @_;
  my $bug = Bugzilla::Bug->create({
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
  push(@bug_ids, $bug->id);
  return $bug;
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

# Create
Bugzilla->set_user($admin);
is(stored_assignee(new_bug(assigned_to => '')),
  undef, 'blank assigned_to on create gives no assignee');
is(stored_assignee(new_bug(assigned_to => '  ')),
  undef, 'whitespace assigned_to on create gives no assignee');
$bug = new_bug(assigned_to => undef);
is(stored_assignee($bug), $bug->component_obj->default_assignee->id,
  'undefined assigned_to on create gives the component default');
is(stored_assignee(new_bug(assigned_to => $unrelated->login)),
  $unrelated->id, 'assigned_to on create is still used');

Bugzilla->set_user(Bugzilla::User->new($unrelated->id));
my $reported_bug = new_bug(assigned_to => '');
is(
  stored_assignee($reported_bug),
  $reported_bug->component_obj->default_assignee->id,
  'blank assigned_to without editbugs gives the component default'
);

# Edit
eval { $reported_bug->set_all({assigned_to => ''}) };
like($@, qr/illegal_change|not allowed|tried to change/i,
  'reporter without editbugs cannot unassign');

Bugzilla->set_user($admin);
$bug = new_bug(assigned_to => $unrelated->login);
$bug->set_all({assigned_to => ''});
my $changes = $bug->update();
is(stored_assignee($bug), undef, 'blank assigned_to on edit unassigns');
is_deeply(
  [map { $_ // '' } @{$changes->{assigned_to}}],
  [$unrelated->login, ''],
  'update() returns the old login and a blank'
);
my ($removed, $added) = $dbh->selectrow_array(
  'SELECT removed, added FROM bugs_activity
     JOIN fielddefs ON fielddefs.id = bugs_activity.fieldid
    WHERE bug_id = ? AND fielddefs.name = ?', undef, $bug->id, 'assigned_to'
);
is($removed, $unrelated->login, 'activity has the old assignee');
is($added // '', '', 'activity has no new assignee');

$bug = Bugzilla::Bug->new($bug->id);
$bug->set_all({assigned_to => ''});
ok(!$bug->update()->{assigned_to}, 'unassigning again changes nothing');

$bug = Bugzilla::Bug->new($bug->id);
$bug->set_all({assigned_to => $unrelated->login});
$bug->update();
is(stored_assignee($bug), $unrelated->id, 'an unassigned bug can be assigned');

$bug = Bugzilla::Bug->new($bug->id);
$bug->set_all({assigned_to => undef});
$bug->update();
is(stored_assignee($bug), undef, 'undefined assigned_to on edit unassigns');

# A user without editbugs can submit the form with the assignee still blank.
Bugzilla->set_user(Bugzilla::User->new($unrelated->id));
$dbh->do('UPDATE bugs SET assigned_to = NULL WHERE bug_id = ?',
  undef, $reported_bug->id);
$reported_bug = Bugzilla::Bug->new($reported_bug->id);
ok(eval { $reported_bug->set_all({assigned_to => ''}); 1 },
  'an unchanged blank assignee is not an illegal change')
  or diag($@);

# strict_isolation must not check the empty user.
Bugzilla->set_user($admin);
{
  local Bugzilla->params->{strict_isolation} = 1;
  no warnings 'redefine';
  local *Bugzilla::User::can_edit_product = sub { return $_[0]->id ? 1 : 0 };
  $bug = Bugzilla::Bug->new($bug->id);
  $bug->set_all({assigned_to => ''});

  # set_all() only does this check when the product changes.
  ok(eval { $bug->_check_strict_isolation(); 1 },
    'unassigning works with strict_isolation')
    or diag($@);
  $bug->update();
  ok(eval { new_bug(assigned_to => ''); 1 },
    'creating an unassigned bug works with strict_isolation')
    or diag($@);
}

# Bugs in the ASSIGNED state need an assignee.
$bug = new_bug(assigned_to => $unrelated->login, bug_status => 'ASSIGNED');
is($bug->bug_status, 'ASSIGNED', 'bug is ASSIGNED');
$bug->set_all({assigned_to => ''});
$bug->update();
is(Bugzilla::Bug->new($bug->id)->bug_status,
  'NEW', 'unassigning an ASSIGNED bug resets it to NEW');

$bug = Bugzilla::Bug->new($bug->id);
ok($bug->is_unassigned, 'is_unassigned is true for an empty assignee');
$bug->set_all({bug_status => 'ASSIGNED'});
ok(!eval { $bug->update(); 1 },
  'an unassigned bug cannot be changed to ASSIGNED');

# The error was caught, so the transaction is still open.
$dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;
is(Bugzilla::Bug->new($bug->id)->bug_status, 'NEW', 'the status did not change');

# WebService
{

  package TestWebService;
  use base qw(Bugzilla::WebService::Bug Bugzilla::WebService::Server);
  sub type { return $_[2] }
}
my $get = sub {
  my ($bug) = @_;

  # Custom fields do not matter here, and the TrackingFlags extension cannot
  # look them up on PostgreSQL.
  no warnings 'redefine';
  local *Bugzilla::active_custom_fields = sub { return () };
  return TestWebService->get({ids => [$bug->id]})->{bugs}->[0];
};
my $result = $get->($bug);
is($result->{assigned_to}, '', 'get returns a blank assigned_to');
ok(!exists $result->{assigned_to_detail}, 'get returns no assigned_to_detail');
$result = $get->(new_bug(assigned_to => $unrelated->login));
is($result->{assigned_to}, $unrelated->login, 'get returns the assignee');
is($result->{assigned_to_detail}->{id},
  $unrelated->id, 'get returns assigned_to_detail');

# Bugmail. Users with a .bugs address, like the admin, never get mail.
my %mail_user
  = map { $_ => create_user("$_-$suffix\@mozilla.example", '*') }
  qw(reporter cc assignee);
$dbh->do(
  'INSERT INTO user_group_map (user_id, group_id, isbless, grant_type)
   VALUES (?, ?, 0, ?)', undef, $mail_user{reporter}->id,
  Bugzilla::Group->check({name => 'editbugs'})->id, GRANT_DIRECT
);

my (@messages, @recipient_ids);
my $capture_mail = sub {
  my ($code) = @_;
  @messages      = ();
  @recipient_ids = ();
  my $process = \&Bugzilla::Hook::process;
  no warnings 'redefine';
  local *Bugzilla::Hook::process = sub {
    my ($name, $args) = @_;
    push(@recipient_ids, keys %{$args->{recipients}})
      if $name eq 'bugmail_recipients';
    goto &$process;
  };
  local *Bugzilla::BugMail::MessageToMTA = sub { push(@messages, $_[0]) };
  local Bugzilla->params->{use_mailer_queue} = 0;
  $code->();
  return [sort map { $_->header('To') } @messages];
};
my $logins = sub { [sort map { $mail_user{$_}->login } @_] };

Bugzilla->set_user(Bugzilla::User->new($mail_user{reporter}->id));
$bug = new_bug(assigned_to => '', cc => [$mail_user{cc}->login]);
Bugzilla->set_user($admin);
is_deeply(
  $capture_mail->(sub { Bugzilla::BugMail::Send($bug->id, {changer => $admin}) }),
  $logins->(qw(reporter cc)),
  'a new unassigned bug mails the reporter and CC only'
);
ok(!(grep { !$_ } @recipient_ids), 'no recipient has id 0');
is($messages[0]->header('X-Bugzilla-Assigned-To') // '',
  '', 'the assignee header is empty');

# Changes are found by timestamp, so make sure that the last mail is older.
my $change_assignee = sub {
  my ($assignee) = @_;
  $dbh->do('UPDATE bugs SET lastdiffed = ? WHERE bug_id = ?',
    undef, '2001-01-01 00:00:00', $bug->id);
  $bug = Bugzilla::Bug->new($bug->id);
  $bug->set_all({assigned_to => $assignee});
  my $changes = $bug->update();
  return $capture_mail->(sub { $bug->send_changes($changes) });
};
is_deeply(
  $change_assignee->($mail_user{assignee}->login),
  $logins->(qw(reporter cc assignee)),
  'assigning an unassigned bug mails the new assignee'
);
is_deeply(
  $change_assignee->(''),
  $logins->(qw(reporter cc assignee)),
  'unassigning a bug mails the old assignee'
);
ok(!(grep { !$_ } @recipient_ids), 'no recipient has id 0 after unassigning');

# Extensions
{
  local Bugzilla->request_cache->{input_params}
    = {needinfo => 1, needinfo_role => 'assigned_to'};
  $bug = Bugzilla::Bug->new($bug->id);
  ok(eval { $bug->set_all({comment => {body => 'needinfo'}}); $bug->update(); 1 },
    'needinfo from an empty assignee is ignored')
    or diag($@);
}

my $blocker = new_bug(blocked => $bug->id);

# MyDashboard only looks at related bugs that are already loaded.
$blocker->blocks_obj;
$blocker->set_all({bug_status => 'RESOLVED', resolution => 'INVALID'});
ok(eval { $blocker->update(); 1 }, 'a bug that blocks an unassigned bug can be closed')
  or diag($@);
$dbh->bz_rollback_transaction() if $dbh->bz_in_transaction;

SKIP: {
  skip('PhabBugz is not available', 2)
    unless eval { require Bugzilla::Extension::PhabBugz::Util; 1 };
  my $is_assigned = \&Bugzilla::Extension::PhabBugz::Util::is_bug_assigned;
  ok(!$is_assigned->($bug), 'PhabBugz: a bug with no assignee is not assigned');
  ok($is_assigned->(new_bug(assigned_to => $unrelated->login)),
    'PhabBugz: a bug with an assignee is assigned');
}

SKIP: {
  skip('Push is not available', 2)
    unless eval { require Bugzilla::Extension::Push::Serialize; 1 };
  my $push = Bugzilla::Extension::Push::Serialize->instance;
  is($push->_user($bug->assigned_to),
    undef, 'Push: an empty assignee is sent as null');
  is($push->_user($unrelated)->{login},
    $unrelated->login, 'Push: a real user is still sent');
}

# Search
my $search_user = create_user("search-$suffix\@mozilla.example", '*');
$dbh->do(
  'INSERT INTO user_group_map (user_id, group_id, isbless, grant_type)
   VALUES (?, ?, 0, ?)', undef, $search_user->id,
  Bugzilla::Group->check({name => 'editbugs'})->id, GRANT_DIRECT
);
$search_user = Bugzilla::User->new($search_user->id);
Bugzilla->set_user($search_user);
my %found = (
  empty => new_bug(assigned_to => ''),
  mine  => new_bug(assigned_to => $search_user->login),
  other => new_bug(assigned_to => $unrelated->login),
);
Bugzilla->set_user($admin);
$found{admin} = new_bug(assigned_to => '');
my %name_of = map { $found{$_}->id => $_ } keys %found;

my $search = sub {
  my ($params, %args) = @_;
  my $search = Bugzilla::Search->new(
    fields => ['bug_id'],
    params => {%$params, bug_id => join(',', keys %name_of)},
    user   => $search_user,
    %args
  );
  return [map { $name_of{$_->[0]} } @{$search->data}];
};
my $sorted = sub { return [sort @{$search->(@_)}] };
my $chart = sub {
  my ($operator, $value, %extra) = @_;
  return $sorted->(
    {f1 => 'assigned_to', o1 => $operator, v1 => $value // '', %extra});
};
my $login = $search_user->login;

foreach my $column (qw(assigned_to assigned_to_realname assignee_last_login)) {
  is_deeply($sorted->({}, fields => ['bug_id', $column]),
    [qw(admin empty mine other)], "a list with the $column column has all bugs");
}
is_deeply(
  [sort @{$search->({}, order => ['assigned_to'])}],
  [qw(admin empty mine other)],
  'a list sorted by assignee has all bugs'
);

is_deeply($chart->('isempty'), [qw(admin empty)], 'assignee is empty');
is_deeply($chart->('isnotempty'), [qw(mine other)], 'assignee is not empty');
foreach my $value ($login, '%user%') {
  my $name = $value eq $login ? 'X' : $value;
  is_deeply($chart->('equals', $value), ['mine'], "assignee is equal to $name");
  is_deeply(
    $chart->('notequals', $value),
    [qw(admin empty other)],
    "assignee is not equal to $name"
  );
}
is_deeply(
  $chart->('equals', $login, n1 => 1),
  [qw(admin empty other)],
  'NOT (assignee is equal to X)'
);
is_deeply(
  $chart->('equals', '%user%', n1 => 1),
  [qw(admin empty other)],
  'NOT (assignee is equal to %user%)'
);
is_deeply(
  $sorted->({
    f1 => 'OP',          n1 => 1,        j1 => 'OR',
    f2 => 'assigned_to', o2 => 'equals', v2 => $login,
    f3 => 'assigned_to', o3 => 'equals', v3 => $unrelated->login,
    f4 => 'CP'
  }),
  [qw(admin empty)],
  'NOT (assignee is equal to X or Y)'
);
is_deeply($chart->('substring', $login), ['mine'], 'assignee contains X');
is_deeply(
  $chart->('notsubstring', $login),
  [qw(admin empty other)],
  'assignee does not contain X'
);
is_deeply($chart->('nowords', $login),
  [qw(admin empty other)], 'assignee contains none of the words X');

is_deeply(
  $chart->(
    'equals', $login, j_top => 'OR',
    f2 => 'reporter', o2 => 'equals', v2 => $login
  ),
  [qw(empty mine other)],
  'assignee or reporter is X finds an unassigned bug that X reported'
);
is_deeply($sorted->({f1 => 'reporter', o1 => 'notequals', v1 => '%assignee%'}),
  [qw(admin empty other)], 'reporter is not equal to %assignee%');

# No assignee counts as an assignee who never logged in.
$dbh->do('UPDATE profiles SET last_seen_date = ? WHERE userid = ?',
  undef, '2020-01-01 00:00:00', $search_user->id);
my %last_login = (f1 => 'assignee_last_login', v1 => '2010-01-01');
foreach my $order ([], ['assignee_last_login']) {
  my $name = @$order ? 'sorted by it' : 'not sorted by it';
  is_deeply(
    $sorted->({%last_login, o1 => 'lessthan'}, order => $order),
    [qw(admin empty other)],
    "assignee last login before a date, $name"
  );
  is_deeply($sorted->({%last_login, o1 => 'greaterthan'}, order => $order),
    ['mine'], "assignee last login after a date, $name");
}

my %email = (email1 => $login, emailassigned_to1 => 1);
is_deeply($sorted->({%email, emailtype1 => 'exact'}),
  ['mine'], 'email1 finds the assignee');
is_deeply($sorted->({%email, emailtype1 => 'exact', emailreporter1 => 1}),
  [qw(empty mine other)], 'email1 finds the assignee or reporter');
is_deeply($sorted->({%email, emailtype1 => 'notequals'}),
  [qw(admin empty other)], 'email1 with notequals finds unassigned bugs');

my $quicksearch = sub {
  my ($query) = @_;
  local Bugzilla->request_cache->{cgi} = Bugzilla::CGI->new('');
  my $params = Bugzilla::CGI->new(quicksearch($query))->Vars;
  return $sorted->({%$params});
};
is_deeply($quicksearch->("ALL assignee:$login"),
  ['mine'], 'quicksearch finds the assignee');
is_deeply($quicksearch->("ALL \@$login"),
  ['mine'], 'quicksearch finds the assignee with @');

# Do not leave unassigned bugs behind.
$dbh->do(
  'UPDATE bugs SET assigned_to = ? WHERE assigned_to IS NULL AND '
    . $dbh->sql_in('bug_id', \@bug_ids),
  undef, $admin->id
);

done_testing;
