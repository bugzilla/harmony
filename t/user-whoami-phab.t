#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
use 5.14.0;
use strict;
use warnings;
use lib qw(. lib local/lib/perl5);

BEGIN { $ENV{LOG4PERL_CONFIG_FILE} = 'log4perl-t.conf' }

use Test::More;
use Bugzilla;
use Bugzilla::WebService::User;

my @warnings;
{
  no warnings 'redefine';
  local $SIG{__WARN__} = sub { push @warnings, @_ };
  local *Bugzilla::params = sub { return {} };
  local *Bugzilla::WebService::User::_ua = sub { die 'unexpected Phabricator request' };

  for my $input ({}, {Phabricator_token => 'unused'}) {
    Bugzilla->input_params($input);
    is(Bugzilla::WebService::User::_user_from_phab_token(), undef,
      'fall back to normal login when PhabBugz is disabled');
  }
}
is_deeply(\@warnings, [], 'no warnings without phabricator_base_uri');

done_testing;
