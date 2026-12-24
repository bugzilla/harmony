# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.
use 5.14.0;
use strict;
use warnings;
use lib qw( . lib local/lib/perl5 );

use Bugzilla::Test::MockLocalconfig urlbase => 'http://bmo.test/';
use Bugzilla::Test::MockDB;
use Bugzilla::Test::MockParams (password_complexity => 'no_constraints');
use Mojo::DOM;
use Bugzilla;
use Test2::V0;

my $have_cmark_gfm = eval {
    require Alien::libcmark_gfm;
    require Bugzilla::Markdown::GFM;
};

plan skip_all => "these tests require Alien::libcmark_gfm" unless $have_cmark_gfm;

my $parser = Bugzilla->markdown;

is($parser->render_html('# header'), "<h1>header</h1>\n", 'Simple header');

is(
  $parser->render_html('`code snippet`'),
  "<p><code>code snippet</code></p>\n",
  'Simple code snippet'
);

is(
  $parser->render_html('https://www.mozilla.org'),
  "<p><a href=\"https://www.mozilla.org\" rel=\"nofollow\">https://www.mozilla.org</a></p>\n",
  'Autolink extension'
);

SKIP: {
  skip("currently no raw HTML is allowed via the safe option", 1);
  is(
    $parser->render_html('<script>hijack()</script>'),
    "&lt;script&gt;hijack()&lt;/script&gt;\n",
    'Tagfilter extension'
  );
}

is(
  $parser->render_html('~~strikethrough~~'),
  "<p><del>strikethrough</del></p>\n",
  'Strikethrough extension'
);

my $table_markdown = <<'MARKDOWN';
| Col1 | Col2 |
| ---- |:----:|
| val1 | val2 |
MARKDOWN

my $table_html = <<'HTML';
<table>
<thead>
<tr>
<th>Col1</th>
<th align="center">Col2</th>
</tr>
</thead>
<tbody>
<tr>
<td>val1</td>
<td align="center">val2</td>
</tr>
</tbody>
</table>
HTML

is($parser->render_html($table_markdown), $table_html, 'Table extension');

my $angle_link =  $parser->render_html("<https://searchfox.org/mozilla-central/rev/76fe4bb385348d3f45bbebcf69ba8c7283dfcec7/mobile/android/base/java/org/mozilla/gecko/toolbar/SecurityModeUtil.java#101>");
my $angle_link_dom = Mojo::DOM->new($angle_link);
my $ahref = $angle_link_dom->at('a[href]');
is($ahref->attr('href'), 'https://searchfox.org/mozilla-central/rev/76fe4bb385348d3f45bbebcf69ba8c7283dfcec7/mobile/android/base/java/org/mozilla/gecko/toolbar/SecurityModeUtil.java#101', 'angle links are parsed properly');

# Test that literal tags are not parsed as HTML, but are instead escaped.
# Need to use a tag that is not likely to get used in a real use case,
# because the bug_format_comment extension hook is allowed to arbitrarily
# modify the comment text, and we don't want to accidentally break a real
# use case where the tag contents might get modified and break our test.
is(
  $parser->render_html('<markdownliteraltesttoken>'),
  "<p>&lt;markdownliteraltesttoken&gt;</p>\n",
  'literal tags work'
);

# Only the lines marked with ">" are quoted. Whitespace between tags is dropped.
my $render = sub {
  my $html = $parser->render_html($_[0]);
  $html =~ s/>\s+</></g;
  $html =~ s/<br>\s*/<br>/g;
  $html =~ s/\s+\z//;
  return $html;
};
my $q = sub { '<blockquote>' . join('', @_) . '</blockquote>' };
my @quotes = (
  ['reply right after a quote', "> quote\nreply", $q->('<p>quote</p>') . '<p>reply</p>'],
  ['CRLF line ends', "> quote\r\nreply\r\nmore",
    $q->('<p>quote</p>') . '<p>reply<br>more</p>'],
  ['reply after an empty line', "> quote\n\nreply", $q->('<p>quote</p>') . '<p>reply</p>'],
  ['quote of several lines', "> one\n> two\nreply",
    $q->('<p>one<br>two</p>') . '<p>reply</p>'],
  ['reply before a quote', "text\n> quote\nreply",
    '<p>text</p>' . $q->('<p>quote</p>') . '<p>reply</p>'],
  ['replies between quotes', "> one\nreply\n> two\nanswer",
    $q->('<p>one</p>') . '<p>reply</p>' . $q->('<p>two</p>') . '<p>answer</p>'],
  ['empty quoted line', "> one\n>\n> two\nreply",
    $q->('<p>one</p>', '<p>two</p>') . '<p>reply</p>'],
  ['separate quotes', "> one\n\n> two", $q->('<p>one</p>') . $q->('<p>two</p>')],
  ['nested quotes', ">> old\n> answer\nreply",
    $q->($q->('<p>old</p>'), '<p>answer</p>') . '<p>reply</p>'],
  ['spaced nested quotes', "> > old\n> answer\nreply",
    $q->($q->('<p>old</p>'), '<p>answer</p>') . '<p>reply</p>'],
  ['reply after a nested quote', ">> old\nreply\n> answer",
    $q->($q->('<p>old</p>')) . '<p>reply</p>' . $q->('<p>answer</p>')],
  ['indented reply', "> quote\n      reply", $q->('<p>quote</p>') . '<p>reply</p>'],
  ['indented reply with a tab', "> quote\n\treply", $q->('<p>quote</p>') . '<p>reply</p>'],
  ['indented line with fewer markers', "> > old\n    > answer",
    $q->($q->('<p>old</p>'), '<p>answer</p>')],
  ['number at the end of a quote', ">> old\n> answer\n> 9.\nreply",
    $q->($q->('<p>old</p>'), '<p>answer<br>9.</p>') . '<p>reply</p>'],
  ['list in a quote', "> - one\n> - two\nreply",
    $q->('<ul><li>one</li><li>two</li></ul>') . '<p>reply</p>'],
  ['wrapped list item in a quote', "> - one\n>   two\n> three",
    $q->('<ul><li>one<br>two<br>three</li></ul>')],
  ['quote in a list item', "- > quote\n  reply",
    '<ul><li>' . $q->('<p>quote</p>') . '<p>reply</p></li></ul>'],
  ['code block in a quote', "> ```\n> a > b\n> ```\nreply",
    $q->("<pre><code>a &gt; b\n</code></pre>") . '<p>reply</p>'],
  ['quote marker in a code block', "```\n> a\nb\n```", "<pre><code>&gt; a\nb\n</code></pre>"],
  ['quote marker in an indented code block', "    > a\n    b",
    "<pre><code>&gt; a\nb\n</code></pre>"],
  ['quote marker inside a line', "a > b\nc", '<p>a &gt; b<br>c</p>'],
  ['angle brackets', "> a <b>\nc < d", $q->('<p>a &lt;b&gt;</p>') . '<p>c &lt; d</p>'],
);
is($render->($_->[1]), $_->[2], "Quotes: $_->[0]") foreach @quotes;

# Very deep quotes must not take long.
my $deep = ('>' x 20_000) . "a\n" . ("b\n" x 20_000);
my $split = Bugzilla::Markdown::_end_quotes_at_unmarked_lines($parser->markdown_parser, $deep);
is($split, ('>' x 20_000) . "a\n\n" . ("b\n" x 20_000), 'Quotes: deep nesting');

done_testing;
