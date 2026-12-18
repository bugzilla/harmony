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
use Bugzilla::Chart;

my $labels = [2025, 2026];
for my $peak (0, 1, 4, 8, 9, 77, 80, 8000) {
  my $scale = Bugzilla::Chart::bar_scale([$labels, [0, $peak]]);
  cmp_ok($scale->{y_min_range}, '>', $peak, "Room above $peak bugs");
  cmp_ok($scale->{y_min_range}, '<=', 2 * $peak + 1,
    'Numeric category names do not affect the range');
}

my $grouped = Bugzilla::Chart::bar_scale([$labels, [12, 48], [80, 32]]);
is_deeply($grouped, Bugzilla::Chart::bar_scale([$labels, [80, 48]]),
  'An additional series can contain the highest bar');

my $small = Bugzilla::Chart::bar_scale([$labels, [1, 2]]);
is($small->{y_tick_number}, 3, 'Small counts use whole-number ticks');

done_testing();
