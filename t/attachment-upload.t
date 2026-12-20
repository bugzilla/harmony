# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

use strict;
use warnings;
use utf8;
use lib qw(. lib local/lib/perl5);
use Test::More;
use Encode       qw(encode);
use MIME::Base64 qw(encode_base64);
use Bugzilla;
use Bugzilla::Attachment;

{

  package Local::Upload;
  sub upload { $_[0]->{file} }
  sub param  { $_[0]->{$_[1]} }
}

sub upload {
  my $cgi
    = bless {contenttypemethod => 'list', contenttypeselection => 'text/plain',
    @_}, 'Local::Upload';
  no warnings 'redefine';
  local *Bugzilla::cgi = sub {$cgi};
  return [Bugzilla::Attachment::get_upload_data(17)];
}

my $text  = "Привет 🙂";
my $bytes = encode('UTF-8', $text);
is_deeply(
  upload(attach_text => $text),
  [$bytes, 'file_17.txt', 'text/plain'],
  'Unicode text is encoded once'
);
is_deeply(
  upload(attach_text => $bytes),
  [$bytes, 'file_17.txt', 'text/plain'],
  'byte input is preserved'
);
is_deeply(
  upload(attach_text => '0'),
  ['0', 'file_17.txt', 'text/plain'],
  'zero is a valid attachment'
);
is_deeply(
  upload(attach_text => "a\r\n\r\nb", ispatch => 1),
  ["a\n\nb", 'file_17.txt', 'text/plain'],
  'patch keeps blank lines'
);
is_deeply(upload(attach_text => ''), [], 'empty form has no attachment');
my $raw = "\x00\xff" . $bytes;
is_deeply(
  upload(data_base64 => encode_base64($raw), filename => 'p.png'),
  [$raw, 'p.png', 'text/plain'],
  'clipboard bytes are unchanged'
);
open my $fh, '<', \$raw or die $!;
is_deeply(
  upload(file => $fh),
  [$fh, $fh, 'text/plain'],
  'file handle is unchanged'
);
done_testing;
