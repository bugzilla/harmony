#!/usr/bin/env perl
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.
use 5.14.0;
use strict;
use warnings;
use utf8;
use lib qw( . lib local/lib/perl5 );
use Test::More;
use Test2::Tools::Mock qw(mock);
use Bugzilla::Test::MockLocalconfig (urlbase => 'http://bugzilla.test/');
use Bugzilla::Test::MockParams;
use Bugzilla;
use Bugzilla::Template;

my %terms = (
  en => {bug => 'bug', comment => 'comment'},
  ru => {bug => 'баг', comment => 'комментарий'},
);
my $bugzilla_mock
  = mock 'Bugzilla' => (override => [languages => sub { [sort keys %terms] }]);
my $template_mock = mock 'Bugzilla::Template' => (
  override => [
    template_var => sub {
      my ($name, $lang) = @_;
      return $terms{$lang // 'en'};
    }
  ]
);

sub references {
  my ($text) = @_;
  my @found;
  Bugzilla::Template::quoteUrls(
    $text, undef, undef, undef,
    sub {
      my ($bug_id, $link_text, $options) = @_;
      push @found, join('#', grep {defined} $bug_id, $options->{comment_num});
      return $link_text;
    }
  );
  return \@found;
}

is_deeply(references('See bug 12 and Bug #34'), ['12', '34'], 'English bug');
is_deeply(references('See bug 12, comment 3'),  ['12#3'], 'English compound');
is_deeply(references('См. баг 56 и Баг #78'),   ['56', '78'], 'Localized bug');
is_deeply(references('См. баг 56, комментарий #2'),
  ['56#2'], 'Localized compound');
is_deeply(references('См. bug 9 комментарий 1'),
  ['9#1'], 'Mixed English and localized compound');
is_deeply(references('debug 5 and bugs 6'), [], 'No partial words');

done_testing;
