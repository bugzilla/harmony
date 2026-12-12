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
use Bugzilla::Test::MockLocalconfig (urlbase => 'http://bugzilla.test/');
use Bugzilla::Test::MockParams      (utf8 => 1);
use Bugzilla::Mailer;
use Email::MIME;
use Encode qw(encode);

sub part {
  my ($body, %attributes) = @_;
  return Email::MIME->create(
    attributes => {encoding => '8bit', %attributes},
    body       => encode('UTF-8', $body),
  );
}

my $text = part('Привет', content_type => 'text/plain');
Bugzilla::Mailer::_encode_text_part($text);
like($text->content_type, qr/charset="?UTF-8"?/i, 'text part declares UTF-8');
is($text->header('Content-Transfer-Encoding'),
  'quoted-printable', 'non-ASCII text uses quoted-printable');
is($text->body, encode('UTF-8', 'Привет'), 'text body is UTF-8 bytes');

my $latin = part('caf', content_type => 'text/plain', charset => 'iso-8859-1');
Bugzilla::Mailer::_encode_text_part($latin);
like($latin->content_type, qr/iso-8859-1/, 'other charsets are kept');

my $binary = part("\x{ff}\x{fe}", content_type => 'application/octet-stream');
Bugzilla::Mailer::_encode_text_part($binary);
is($binary->content_type, 'application/octet-stream',
  'non-text parts get no charset');
is($binary->header('Content-Transfer-Encoding'),
  '8bit', 'non-text parts keep their encoding');

done_testing;
