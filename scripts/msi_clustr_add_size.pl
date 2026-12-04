#!/usr/bin/env perl
use strict;
use warnings;

# usage: fasta file cluster_info [min_nreads]
my $representative = "";
my $nmembers = 0;
my $nreads = 0;
my $file2update = shift;
my $clusterfile = shift;
my $min_nreads = shift;
if ( !defined $min_nreads || $min_nreads eq "" ) {
       $min_nreads = 1;
}
print STDERR "min nreads=$min_nreads\n";
open(my $fh, '<', $file2update)
    or die "Could not open file '$file2update' $!";

open(my $fi, '<', $clusterfile)
    or die "Could not open file '$clusterfile' $!";

my $pick = 0;
## input is the output of clstr_sort_by.pl from cdhit
## file2 update should be a fasta file (sequence lines should not be truncated - only one line per entry)
##
my %nreads_h;
my %nmembers_h;
my $nclusters = 0;
while(my $ll = <$fi>){
    chomp($ll);    
    if ($ll =~ /^>/) {
	## new cluster
	if ( $nmembers > 0 ) {
	    $nmembers_h{"$representative"} = $nmembers;
	    $nreads_h{"$representative"} = $nreads;
	}
	print STDERR "." if ( $nclusters % 1000 == 0 );
	$nclusters++;
	$nmembers = 0;
	$nreads = 0;	    
	$representative = "";
    } else {
	$nmembers++;	
	if ( $ll =~ /\*$/ ) {
	    $pick = 1;
	}
	$ll =~ s/\.\.\..*//;
	$ll =~ s/.*\>/\>/;

	if ( $pick > 0 ) {
	    $representative = $ll;
	    $pick = 0;
	}
	my $size = 0;
	if ($ll =~ /:size=(\d+)$/) {
	    $size = $1;
	} else {
	    print STDERR "ERROR\n";
	    exit 1;
	}
	$nreads += $size;
    }
}

if ( $nmembers > 0 ) {
    $nmembers_h{"$representative"} = $nmembers;
    $nreads_h{"$representative"} = $nreads;
}
##
print STDERR "Updating number of members and numbers of reads per cluster in $file2update\n";

print STDERR (scalar keys %nmembers_h)."\n";
print STDERR (scalar keys %nreads_h)."\n";

print STDERR "================================================================================\n";
my $to_print = 1;
while (my $line = <$fh>) {
    chomp $line;    
    if ($line =~ /^>/) {
	## > is part of the representative sequence
	my ($rep, $rline) = split (/\s+/, $line, 2);
	$representative = $rep;
	$rline = "" unless defined $rline;
	$rline =~ s/\s+/:/g;

	$nmembers = $nmembers_h{"$representative"};
	$nreads = $nreads_h{"$representative"};
	if ( !defined $nreads || !defined $nmembers || $nreads eq "" || $nmembers eq "" ) {
	       print STDERR "$representative not found in $clusterfile\n";
	       exit 1;
	}
	if ( $nreads >= $min_nreads ) {
	       $representative =~ s/\s+/:/g;
	       print "$representative:$rline:members=$nmembers:size=$nreads\n";
	       $to_print = 1;
        } else {
      	       $to_print = 0;
	}
    } else {
	print "$line\n" if ( $to_print == 1 );
    }    
}
