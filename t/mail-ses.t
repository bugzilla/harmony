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
use Bugzilla::Constants;

Bugzilla->usage_mode(USAGE_MODE_CMDLINE);
my $template = Bugzilla->template_inner('en');
sub render {
  my ($name, $vars) = @_;
  my $text = '';
  $template->process("$name.txt.tmpl", $vars, \$text) or die $template->error;
  return $text;
}

my $base = 'https://example.invalid/bugs/';
local Bugzilla->localconfig->{urlbase} = $base;
my $mail = render('email/ses-complaint', {user => {id => 42}});
my $link = $base . 'editusers.cgi?action=edit&userid=42';
like($mail, qr/^\Q$link\E$/m,
  'The editor link preserves the base path with a single separator');

done_testing();
