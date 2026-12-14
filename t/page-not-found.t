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
use lib qw( . lib local/lib/perl5 );

BEGIN {
  $ENV{LOG4PERL_CONFIG_FILE}     = 'log4perl-t.conf';
  $ENV{BUGZILLA_DISABLE_HOSTAGE} = 1;
}

use Bugzilla::Test::MockLocalconfig (urlbase => 'http://bmo.test');
use Bugzilla::Test::MockDB;
use Bugzilla::Test::MockParams;
use Test2::V0;
use Test::Mojo;

my $t = Test::Mojo->new('Bugzilla::App');

# Each id is requested twice: page.cgi is compiled once per process, so the
# response must not depend on the first request.
foreach my $id (('no-such-page.html', '../etc.html', 'bad id') x 2) {
  $t->get_ok('/page.cgi', form => {id => $id})
    ->status_is(404)
    ->content_type_like(qr{^text/html})
    ->text_is(title => 'Page Not Found');
}

$t->get_ok('/page.cgi', form => {id => 'bug-writing.html'})
  ->status_is(200)
  ->text_unlike(title => qr/Not Found/);

done_testing;
