#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

###############################################################################
# This CGI is a general template display engine. To display templates using it,
# put them in the "pages" subdirectory of en/default, call them
# "foo.<ctype>.tmpl" and use the URL page.cgi?id=foo.<ctype> , where <ctype> is
# a content-type, e.g. html.
###############################################################################

use 5.14.0;
use strict;
use warnings;

use lib qw(. lib local/lib/perl5);

use Bugzilla;
use Bugzilla::Error;
use Bugzilla::Hook;
use Bugzilla::Search::Quicksearch;

###############
# Subroutines #
###############

# For quicksearch.html.
sub quicksearch_field_names {
  my $fields = Bugzilla::Search::Quicksearch->FIELD_MAP;
  my %fields_reverse;

  # Put longer names before shorter names.
  my @nicknames = sort { length($b) <=> length($a) } (keys %$fields);
  foreach my $nickname (@nicknames) {
    my $db_field = $fields->{$nickname};
    $fields_reverse{$db_field} ||= [];
    push(@{$fields_reverse{$db_field}}, $nickname);
  }
  return \%fields_reverse;
}

###############
# Main Script #
###############

Bugzilla->login();

my $cgi      = Bugzilla->cgi;
my $template = Bugzilla->template;

# Render the usual error page with a 404 status. The objects are looked up
# here, not captured, because a named sub would keep those of the first request.
sub page_not_found {
  my ($page_id) = @_;
  my $template = Bugzilla->template;
  print Bugzilla->cgi->header(-status => '404 Not Found', -type => 'text/html');
  $template->process('global/user-error.html.tmpl',
    {error => 'page_not_found', page_id => $page_id})
    || ThrowTemplateError($template->error());
  exit;
}

my $id = $cgi->param('id');
if ($id) {

  # Be careful not to allow directory traversal.
  my ($page, $type) = $id =~ /\A([\w\-\/.]+)\.(\w+)\z/;
  if (!$page || $id =~ /\.\./) {
    page_not_found($id);
  }

  my %vars = (quicksearch_field_names => \&quicksearch_field_names,);
  Bugzilla::Hook::process('page_before_template',
    {page_id => $id, vars => \%vars});

  my $format = $template->get_format("pages/$page", undef, $type, 1);
  unless ($format) {
    page_not_found($id);
  }

  $cgi->param('id', $id);

  print $cgi->header($format->{'ctype'});

  $template->process("$format->{'template'}", \%vars)
    || ThrowTemplateError($template->error());
}
else {
  ThrowUserError("no_page_specified");
}
