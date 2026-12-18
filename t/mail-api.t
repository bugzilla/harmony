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

for my $case (['', '', 0], ['ab', '', 0], ['ab', 'cd', 0], ['ab', 'ab', 1]) {
  my ($configured, $app_id, $match) = @$case;
  local Bugzilla->params->{phabricator_app_id} = $configured;
  my $mail = render('email/new-api-key',
    {new_key => {description => 'sample', app_id => $app_id}});
  is($mail =~ /automatically created by Mozilla's Phabricator/ ? 1 : 0,
    $match, "Configured '$configured', key '$app_id'");
  like($mail, qr/sample/, 'Include the key description');
}

done_testing();
