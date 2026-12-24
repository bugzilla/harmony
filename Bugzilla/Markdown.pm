# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.
#
# This Source Code Form is "Incompatible With Secondary Licenses", as
# defined by the Mozilla Public License, v. 2.0.

package Bugzilla::Markdown;
use 5.14.0;
use Moo;

use Encode;
use Mojo::DOM;
use Mojo::Util qw(trim);
use HTML::Escape qw(escape_html);
use List::MoreUtils qw(any);

has 'markdown_parser' => (is => 'lazy');
has 'bugzilla_shorthand' => (
  is      => 'ro',
  default => sub {
    require Bugzilla::Template;
    \&Bugzilla::Template::quoteUrls;
  }
);

sub _build_markdown_parser {
  if (Bugzilla->has_feature('alien_cmark')) {
    require Bugzilla::Markdown::GFM;
    require Bugzilla::Markdown::GFM::Parser;
    return Bugzilla::Markdown::GFM::Parser->new({
      hardbreaks    => 1,
      validate_utf8 => 1,
      safe          => 1,
      extensions    => [qw( autolink tagfilter table strikethrough )],
    });
  }
  else {
    return undef;
  }
}

my $MARKDOWN_OFF = quotemeta '#[markdown(off)]';
sub render_html {
  my ($self, $markdown, $bug, $comment, $user) = @_;
  my $parser = $self->markdown_parser;
  return escape_html($markdown) unless $parser;

  # This makes sure we never handle > foo text in the shortcuts code.
  local $Bugzilla::Template::COLOR_QUOTES = 0;

  if ($markdown =~ /^\s*$MARKDOWN_OFF\n/s) {
    my $text = $self->bugzilla_shorthand->(trim($markdown), $bug);
    my $dom = Mojo::DOM->new($text);
    $dom->find('*')->each(sub {
      my ($e) = @_;
      my $attr = $e->attr;
      foreach my $key (keys %$attr) {
        $attr->{$key} =~ s/\s+/ /gs;
      }
    });
    $text = $dom->to_string;
    my @p = split(/\n{2,}/, $text);
    my $html = join("\n", map { s/\n/<br>\n/gs; "<p>$_</p>\n" } @p );
    return $html;
  }

  # Replace < with \x{FFFD} (special unicode replacement character),
  # and remove \x{FFFD} later.
  $markdown =~ tr/\x{FFFD}//d;
  $markdown =~ s{<(?!https?://)}{\x{FFFD}}gs;

  # Separating a line may change how the lines below it are parsed, so repeat
  # until nothing changes. One pass is nearly always enough.
  for (1 .. 10) {
    my $separated = _end_quotes_at_unmarked_lines($parser, $markdown);
    last if $separated eq $markdown;
    $markdown = $separated;
  }


  my @valid_text_parent_tags = ('h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'p', 'li', 'td');
  my @bad_tags               = qw( img );
  my $bugzilla_shorthand     = $self->bugzilla_shorthand;
  my $html                   = decode('UTF-8', $parser->render_html($markdown));

  $html =~ s/\x{FFFD}/&lt;/g;
  my $dom = Mojo::DOM->new($html);
  $dom->find(join(', ', @bad_tags))->map('remove');

  $dom->find("a[href]")->grep(\&_is_external_link)->map(attr => rel => 'nofollow');
  $dom->find(join ', ', @valid_text_parent_tags)->map(sub {
    my $node = shift;
    $node->descendant_nodes->map(sub {
      my $child = shift;
      if ( $child->type eq 'text'
        && $child->children->size == 0
        && any { $child->parent->tag eq $_ } @valid_text_parent_tags)
      {
        my $text = $child->content;
        $child->replace(Mojo::DOM->new($bugzilla_shorthand->($text, $bug)));
      }
      return $child;
    });
    return $node;
  });
  return $dom->to_string;

}

# CommonMark lets a quoted paragraph continue on lines without the ">" marker,
# so a reply typed right below a quote becomes part of it. In Bugzilla only the
# marked lines are quoted. Put an empty line before such a continuation, taking
# the extent of the quotes from the parser itself, which knows about code
# blocks and lists. Lines with fewer markers than the quote they continue are
# handled in the same way.
sub _end_quotes_at_unmarked_lines {
  my ($parser, $markdown) = @_;
  return $markdown unless $markdown =~ /^[\s\d>.)*+-]*>/m;

  # Quotes are listed in document order, the outer ones first.
  my $html = $parser->render_html($markdown, {sourcepos => 1});
  my @quotes;
  while ($html =~ /<blockquote data-sourcepos="(\d+):(\d+)-(\d+):\d+">/g) {
    push @quotes, {first => $1, column => $2, last => $3};
  }
  return $markdown unless @quotes;

  my ($result, $number, $depth, @open) = ('', 0, 0);
  foreach my $line (split /(?<=\n)|(?<=\r)(?!\n)/, $markdown) {
    $number++;
    pop @open while @open && $open[-1]{last} < $number;
    my $starts_quote = 0;
    while (@quotes && $quotes[0]{first} == $number) {
      push @open, shift @quotes;
      $starts_quote = 1;
    }

    my ($markers, $spaces, $text) = $line =~ /^((?:[ \t]*>)*)([ \t]*)(.*)/s;
    my $marked = $markers =~ tr/>//;
    if ($starts_quote || $marked >= @open) {
      $depth = @open;
    }
    elsif ($text =~ /\S/) {
      if ($marked < $depth) {
        # The indentation of a continuation line means nothing. Keep only as
        # much as the quote itself has, or the line may turn into a code block.
        my $prefix = '';
        my $indent = sub {
          my ($spaces, $level) = @_;
          $spaces =~ s/\t/    /g;
          my $limit = $open[$level]{column} - 1 - length $prefix;
          $limit = 1 if $level && $limit < 1;
          return substr $spaces, 0, $limit > 0 ? $limit : 0;
        };
        my $level = 0;
        $prefix .= $indent->($1, $level++) . '>' while $markers =~ /([ \t]*)>/g;
        $result .= "$prefix\n";
        $line = $prefix . $indent->($spaces, $marked) . $text;
      }
      $depth = $marked;
    }
    $result .= $line;
  }
  return $result;
}

sub _is_external_link {
  # the urlbase, without the trailing /
  state $urlbase = substr(Bugzilla->localconfig->urlbase, 0, -1);

  return index($_->attr('href'), $urlbase) != 0;
}


1;
