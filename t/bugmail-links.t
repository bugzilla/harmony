# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

use strict;
use warnings;
use Test::More;
use Template;

my $urlbase = 'https://bugs.example.org/tracker/';
my $author
  = {id => 2, email => 'writer@example.org', name => 'Writer', is_enabled => 1};
my $tt = Template->new({
  INCLUDE_PATH => 'template/en/default',
  ENCODING     => 'utf8',
  BLOCKS       => {
    'global/field-descs.none.tmpl'  => sub {''},
    'global/reason-descs.none.tmpl' => sub {''},
  },
  FILTERS => {
    map({ $_ => sub { $_[0] } } qw(none js email css_class_quote)),
    bug_link => [
      sub {
        return sub { $_[0] }
      },
      1
    ],
    quoteUrls => [
      sub {
        my ($context, $bug, $comment, $user, $options) = @_;
        ok($options->{full_url}, "requests absolute links in comments");
        return sub { $_[0] };
      },
      1
    ],
  },
});
my $out = '';
$tt->process(
  'email/bugmail.html.tmpl',
  {
    urlbase         => $urlbase,
    basepath        => '/tracker/',
    bug             => {id => 17, lastdiffed   => 1},
    to_user         => {id => 1,  bless_groups => []},
    changer         => $author,
    diffs           => [{field_name => 'dependson', who => $author, new => '42'}],
    new_comments    => [{count => 3, author => $author, body_full => 'See bug 42'}],
    referenced_bugs => [{id    => 42, short_desc => 'Example'}],
    display_value   => sub { $_[1] },
  },
  \$out
) or die $tt->error;
unlike($out, qr/<base\b/i, "does not rely on an email client's base URL");
like(
  $out,
  qr{href="\Q${urlbase}show_bug.cgi?id=42\E"},
  "absolute dependency URL"
);
like(
  $out,
  qr{href="\Q${urlbase}show_bug.cgi?id=17#c3\E"},
  "absolute action URL"
);
my @authors = $out =~ /href="mailto:writer\@example\.org"/g;
is(scalar @authors, 2, "preserves mailto links for changer and commenter");
done_testing;
