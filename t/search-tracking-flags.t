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
use Bugzilla::Search;

# Stop after the first query. No database or extension tables are needed.
{
  package Local::Search;
  use parent -norequire, 'Bugzilla::Search';
  sub COLUMNS { $_[0]->{columns} }
  sub _sql    { return 'SELECT bugs.bug_id FROM bugs' }
}

{
  package Local::DB;
  sub selectall_arrayref { return [] }
  sub id { return 0 }
}

sub run_search {
  my @fields = @_;
  my $search = bless {
    fields  => \@fields,
    columns => {map { $_ => {name => "bugs.$_"} } @fields},
    params  => {},
  }, 'Local::Search';
  $search->data;
  return $search->{tracking_flags};
}

{
  no warnings qw(once redefine);
  my $db = bless {}, 'Local::DB';
  local *Bugzilla::dbh  = sub { $db };
  local *Bugzilla::user = sub { $db };
  local *Bugzilla::tracking_flag_names;
  is_deeply(run_search('bug_id'), [], 'Search works without TrackingFlags');

  my @flags = map { "cf_tracking_$_" } 1 .. 31;
  local *Bugzilla::tracking_flag_names = sub { @flags };
  is_deeply(run_search(@flags[0 .. 29]), [], '30 flags stay in the query');
  is_deeply(run_search('bug_id', @flags), \@flags,
    'More than 30 flags are retrieved separately');
}
done_testing();
