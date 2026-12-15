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
use Bugzilla::Install::Util qw(include_languages);
use Test::More;

sub check_languages {
  my ($wanted, $supported, $expected, $description) = @_;
  no warnings 'redefine';
  local *Bugzilla::Install::Util::supported_languages = sub { $supported };
  is_deeply([include_languages({ language => $wanted })], $expected, $description);
}

check_languages(['ru-RU'], [qw(en ru)], [qw(ru en)], 'regional preference with only a base pack');
check_languages(['ru-RU'], [qw(en ru ru-RU)], [qw(ru-RU en)], 'installed regional pack wins');
check_languages([qw(fr-CH en-GB en fr)], [qw(en fr)], [qw(en fr)], 'respect explicit fallback order from bug 258246');
check_languages([qw(en ru-RU)], [qw(en ru)], ['en'], 'explicit English wins over an inferred parent');
check_languages(['zh-hANT-TW'], [qw(en zh zh-Hant)], [qw(zh-Hant en)], 'nearest installed parent, ignoring case');
check_languages(['de-CH'], [qw(en de-DE)], ['en'], 'do not substitute an unrequested sibling locale');
check_languages(['fr'], [qw(en fr-CA)], [qw(fr-CA en)], 'preserve matching a regional pack for a base preference');
done_testing;
