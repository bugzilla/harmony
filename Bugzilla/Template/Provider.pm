# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

package Bugzilla::Template::Provider;
use 5.14.0;
use strict;
use warnings;
use parent 'Template::Provider';

sub paths {
  my ($self) = @_;
  my $path = $self->{INCLUDE_PATH};
  # The upstream limit prevents recursive expansion of dynamic path generators.
  # Literal extension/locale directories need one iteration per entry.
  return $self->SUPER::paths() if grep { ref } @$path;
  local $Template::Provider::MAX_DIRS =
    @$path >= $Template::Provider::MAX_DIRS
    ? @$path + 1
    : $Template::Provider::MAX_DIRS;
  return $self->SUPER::paths();
}

1;
