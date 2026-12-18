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

like(render('email/whine', {}), qr/\S+ bug tracking system/,
  'The site name and the word bug are separated');
my $bug = {bug_id => 1, bug_status => 'RESOLVED', resolution => 'FIXED'};
my $mail = render('whine/mail', {queries => [{title => 'List', bugs => [$bug]}]});
for my $field (qw(Type Priority Severity Platform Assignee Status Resolution Summary)) {
  like($mail, qr/^[ \t]*\Q$field\E:/m, "$field starts on a new line");
}

done_testing();
