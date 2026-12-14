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
use Bugzilla::CGI;

sub disposition {
  my ($prefix) = @_;
  my $cgi      = bless {}, 'Bugzilla::CGI';
  $cgi->set_dated_content_disp('attachment', $prefix, 'csv');
  return $cgi->{_content_disp};
}

like(
  disposition('bugs'),
  qr/\Aattachment; filename="bugs-\d{4}-\d\d-\d\d\.csv"\z/,
  'ASCII names have no extended parameter'
);

my $unicode = disposition('Мои баги');
like(
  $unicode,
  qr/\Aattachment; filename="_+-\d{4}-\d\d-\d\d\.csv"; /,
  'Unicode names have an ASCII fallback'
);
like(
  $unicode,
  qr/filename\*=UTF-8''%D0%9C%D0%BE%D0%B8_%D0%B1%D0%B0%D0%B3%D0%B8-\d{4}-/,
  'Unicode names are percent-encoded as UTF-8'
);
like(
  disposition(qq{a"b\\c\r\nd}),
  qr/\Aattachment; filename="a\\"b_c__d-/,
  'Quotes are escaped and control characters replaced'
);

done_testing;
