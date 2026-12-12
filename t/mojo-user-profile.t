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

BEGIN {
  $ENV{LOG4PERL_CONFIG_FILE} = 'log4perl-t.conf';
  $ENV{BUGZILLA_DISABLE_HOSTAGE} = 1;
}

use Bugzilla::Test::MockDB;
use Bugzilla::Test::MockParams (user_info_class => 'CGI', user_verify_class => 'DB');
use Bugzilla::Test::Util qw(create_user);
use Test2::V0;
use Test2::Tools::Mock;
use Test::Mojo;

skip_all 'UserProfile is disabled' unless Bugzilla->has_extension('UserProfile');

my $has_extension = Bugzilla->can('has_extension');
my $mock = mock 'Bugzilla' => (
  override => [
    has_extension => sub { return $_[1] ne 'BugModal' && $has_extension->(@_) },
  ],
);
my $login = 'profile-test@example.invalid';
my $user  = create_user($login, '*');
my $t     = Test::Mojo->new('Bugzilla::App');
$t->get_ok('/user_profile?user_id=' . $user->id)->status_is(200)
  ->element_exists('#user_profile_table .vcard')
  ->text_like('title' => qr/profile-test/)
  ->content_unlike(qr/\Q$login\E/);

done_testing;
