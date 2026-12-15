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

plan skip_all => 'Linux only' unless $^O eq 'linux';

# Simulate a minimal installation regardless of the test host's packages.
local $INC{'Linux/Smaps/Tiny.pm'} = undef;
local $INC{'BSD/Resource.pm'} = undef;
require Bugzilla::App::Plugin::SizeLimit;

my $limit = 0;
my @warnings;
{
  no warnings qw(once redefine);
  local *Bugzilla::localconfig = sub { bless {}, 'LocalConfig' };
  local *LocalConfig::size_limit = sub { $limit };
  local *Bugzilla::App::Plugin::SizeLimit::WARN = sub { push @warnings, @_ };

  my $plugin = Bugzilla::App::Plugin::SizeLimit->new;
  $plugin->register(undef, {});
  is(scalar @warnings, 0, 'disabled limit is silent');

  $limit = 750_000;
  $plugin->register(undef, {});
  is(scalar @warnings, 1, 'warn once at registration');
  like($warnings[0], qr/size_limit.*Linux::Smaps::Tiny/, 'name missing module');
}
done_testing;
