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
use lib qw(. lib local/lib/perl5);
use Test::More;
use File::Temp qw(tempdir);
use Encode     qw(encode);
use Bugzilla;
use Bugzilla::BugMail;
use Bugzilla::Mailer;

my $text = "Привет \x{1F642}";
my $header
  = "From: sender\@example.org\nTo: user\@example.org\nSubject: $text\n";
{

  package Local::Fixture;
  sub urlbase {'https://bugs.example.org/'}
  sub setting { $_[0]->{$_[1]} }

  sub process {
    my ($self, $template, $vars, $out) = @_;
    $$out
      = $template =~ /-header/ ? $header
      : $template =~ /html/    ? "<p>$text</p>"
      :                          $text;
    return 1;
  }
}

my $fixture = bless {lang => 'ru'}, 'Local::Fixture';
my $dir     = tempdir(CLEANUP => 1);
{
  no warnings qw(redefine once);
  local *Bugzilla::template_inner = sub {$fixture};
  local *Bugzilla::localconfig    = sub {$fixture};
  local *Bugzilla::params         = sub { {utf8 => 1} };
  local *Bugzilla::dbh            = sub {undef};

  # Older Email::Simple releases silently accept wide characters.
  # Check the octets before the final transport conversion masks the issue.
  local *Bugzilla::Hook::process = sub {
    my ($hook, $args) = @_;
    return unless $hook eq 'mailer_before_send';
    ok(!utf8::is_utf8($args->{email}->as_string), 'MIME contains octets');
  };
  local *Bugzilla::Bloomfilter::lookup = sub {0};
  local *Bugzilla::get_param_with_override
    = sub { $_[1] eq 'mail_delivery_method' ? 'Test' : 0 };
  local *Bugzilla::Mailer::bz_locations = sub { {datadir => $dir} };
  local *Bugzilla::Mailer::sendmail     = sub { die 'unexpected delivery' };

  for my $format (qw(text html raw bytes)) {
    subtest $format => sub {
      my @warnings;
      local $SIG{__WARN__} = sub { push @warnings, @_ };
      $fixture->{email_format} = $format;
      my $msg
        = $format eq 'raw'   ? "$header\n$text"
        : $format eq 'bytes' ? encode('UTF-8', "$header\n$text")
        :   Bugzilla::BugMail::_generate_bugmail({to_user => $fixture});
      MessageToMTA($msg);
      open my $fh, '<:raw', "$dir/mailer.testfile" or die $!;
      local $/;
      my $wire = <$fh>;
      close $fh;
      unlink "$dir/mailer.testfile" or die $!;
      $wire =~ s/\A\n\nFrom - [^\n]*\n//;
      my $email = Email::MIME->new($wire);
      is($email->header_str('Subject'), $text, 'UTF-8 subject');
      my @parts = $email->parts;
      is($parts[0]->body_str, $text,          'UTF-8 plain text');
      is($parts[1]->body_str, "<p>$text</p>", 'UTF-8 HTML') if $format eq 'html';
      is_deeply(\@warnings, [], 'no MIME warnings');
    };
  }
}
done_testing;
