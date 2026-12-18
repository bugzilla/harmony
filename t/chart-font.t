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
use Bugzilla;
use Bugzilla::Template;
use File::Temp qw(tempfile);
use Test::More;

# Exercise the template callback without requiring GD or system fonts.
{
  package Local::Graph;
  our $AUTOLOAD;
  sub AUTOLOAD {
    my ($self, $path, $size) = @_;
    my ($field) = $AUTOLOAD =~ /::set_(\w+)_font$/ or die $AUTOLOAD;
    $self->{$field} = $path;
  }
  sub DESTROY { }
}

{
  package Local::Pie;
  our @ISA = qw(Local::Graph);
  sub isa { $_[1] eq 'GD::Graph::pie' || shift->SUPER::isa(@_) }
}

my $config = Bugzilla->localconfig;
my ($fh, $path) = tempfile(SUFFIX => '.ttf', UNLINK => 1);
my $graph = bless {}, 'Local::Graph';
my $pie = bless {}, 'Local::Pie';
{
  no warnings qw(once redefine);
  local *GD::Text::can_do_ttf = sub { 1 };
  for my $file ('', "$path.missing.ttf") {
    local $config->{font_file} = $file;
    Bugzilla::Template::_set_graph_font($graph);
    is_deeply($graph, {}, 'No usable file keeps the built-in fonts');
  }

  local $config->{font_file} = $path;
  Bugzilla::Template::_set_graph_font($graph);
  is_deeply($graph, {map { $_ => $path }
      qw(title x_label y_label x_axis y_axis legend values)}, 'Axis chart fonts');
  Bugzilla::Template::_set_graph_font($pie);
  is_deeply($pie, {map { $_ => $path } qw(title label value)}, 'Pie chart fonts');

  local *GD::Text::can_do_ttf = sub { 0 };
  my $fallback = bless {}, 'Local::Graph';
  Bugzilla::Template::_set_graph_font($fallback);
  is_deeply($fallback, {}, 'GD without FreeType keeps built-in fonts');
}
done_testing();
