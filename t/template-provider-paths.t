# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

use 5.14.0;
use strict;
use warnings;
use lib qw(. lib);
use Test::More;
use Bugzilla::Template::Provider;

my @dirs = map { "extensions/$_/template/en/default" } 1 .. 100;
my $provider = Bugzilla::Template::Provider->new({INCLUDE_PATH => \@dirs});
is_deeply($provider->paths(), \@dirs, 'a long literal include path retains its order');

{
  local $Template::Provider::MAX_DIRS = 3;
  my $recursive;
  $recursive = sub { return [$recursive] };
  my $dynamic = Bugzilla::Template::Provider->new({INCLUDE_PATH => [$recursive]});
  ok(!$dynamic->paths(), 'recursive dynamic paths keep the upstream guard');
  like($dynamic->error(), qr/INCLUDE_PATH exceeds 3 directories/, 'reports the configured limit');
}

done_testing();
