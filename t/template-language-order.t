# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

use strict;
use warnings;
use lib qw(. lib);
use Test::More;
use Bugzilla::Install::Util ();

sub languages {
  return Bugzilla::Install::Util::_wanted_to_actual_languages(
    [@_], [qw(en ru-RU fr-CA fr-FR)]);
}

is_deeply(languages(qw(ru-RU ru)), [qw(ru-RU en)], 'overlapping ranges');
is_deeply(languages(qw(en en ru)), [qw(en ru-RU)], 'keep English first');
is_deeply(languages(qw(fr-FR fr ru fr)), [qw(fr-FR fr-CA ru-RU en)],
  'retain distinct dialects and fallbacks in first-match order');
is_deeply(languages('xx'), ['en'], 'default to English');

done_testing;
