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

my $vars = {group => {name => 'sample', idle_member_removal => 30}};
my $base = 'admin/groups/email/idle-member-removal';
my $subject = render("$base-header", $vars);
my ($site) = $subject =~ /^Subject: \[([^\]]+)\]/m;
ok($site, 'Group removal subject identifies the site');
like(render($base, $vars), qr/to \Q$site\E in '30' days/,
  'Body uses the same site name');

done_testing();
