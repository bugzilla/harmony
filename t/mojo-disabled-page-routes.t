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
use Test2::V0;
use Test2::Tools::Mock;
use Test::Mojo;

my $has_extension = Bugzilla->can('has_extension');
my %disabled = map { $_ => 1 } qw(Splinter UserProfile RequestNagger);
my $mock = mock 'Bugzilla' => (
  override => [
    has_extension => sub { return !$disabled{$_[1]} && $has_extension->(@_) },
  ],
);
my $t = Test::Mojo->new('Bugzilla::App');
foreach my $path (qw(/review /user_profile /userprofile /request_defer)) {
  $t->get_ok($path)->status_is(404);
}

done_testing;
