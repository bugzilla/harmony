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

use Bugzilla::Install::Util qw(include_languages);
use Test::More;

local $ENV{SERVER_SOFTWARE};
delete $ENV{SERVER_SOFTWARE};

my $cache = Bugzilla::Install::Util::_cache();
local $cache->{supported_languages} = [qw(en ru)];
local $cache->{browser_language} = {accept_language => 'ru'};

is_deeply([include_languages()], [qw(ru en)],
  'native requests use the browser language with an English fallback');

$cache->{browser_language}->{cookie} = 'en';
is_deeply([include_languages()], [qw(en ru)],
  'the language cookie takes precedence over the browser header');

done_testing;
