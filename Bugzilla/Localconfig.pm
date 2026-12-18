# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

package Bugzilla::Localconfig;
use 5.14.0;
use Moo;
use MooX::StrictConstructor;

use Bugzilla::Install::Localconfig qw(LOCALCONFIG_VARS);

foreach my $var (LOCALCONFIG_VARS) {
  if ($var->{lazy}) {
    has $var->{name} => (is => 'lazy');
  }
  else {
    has $var->{name} => (is => 'ro', required => 1);
  }
}

has 'basepath' => (is => 'lazy');

# Older installations may not have a configured chart font.
sub _build_font_file { return '' }

# Use the site's URL as the default Canonical URL
sub _build_canonical_urlbase {
  my ($self) = @_;
  $self->urlbase;
}

sub _build_basepath {
  my ($self) = @_;
  my $path = $self->urlbase;
  $path =~ s/^https?:\/\/.*?\//\//;
  return $path;
}

1;
