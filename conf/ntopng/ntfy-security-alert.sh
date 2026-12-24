#!/usr/bin/perl
use strict;
use warnings;
use JSON::PP qw(decode_json);
use Digest::MD5 qw(md5_hex);

# ntopng Shell Alert Recipient -> ntfy.sh (Priority 5 / max)
# Reads a single ntopng alert JSON from stdin and forwards critical
# blacklist / malware / C2 detections to https://ntfy.sh/$NTFY_ALERT_TOPIC.

my $topic = $ENV{NTFY_ALERT_TOPIC} // '';
exit 0 if $topic eq '';

my $raw = do { local $/; <STDIN> } // '';
$raw =~ s/^\s+|\s+$//g;

my $is_test = (grep { $_ eq '--test' } @ARGV) ? 1 : 0;

my %FLOW_ALERTS = (
    1  => 'Blacklisted Flow',
    2  => 'Blacklisted Country',
    9  => 'Blacklisted Client Contact',
    13 => 'Blacklisted Server Contact',
    47 => 'Suspicious DGA Domain',
    79 => 'Malicious TLS/JA4 Fingerprint',
    80 => 'Malicious SHA1 Certificate',
    98 => 'Malware Host Contacted',
);

my %OTHER_ALERTS = (
    4178 => 'Local Host Blacklisted',
);

my ($title, $body, $dedup_key);

if ($is_test || $raw eq '' || $raw eq '{}') {
    $title = 'ntopng Security Alert Test (CRITICAL)';
    $body  = "ntopng blacklist/malware alerting is active at MAX priority.\n"
           . "Any connection to a blacklisted IP, domain, or malware host will trigger an urgent alert like this.";
    $dedup_key = '';
} else {
    my $alert = eval { decode_json($raw) };
    exit 0 unless ref($alert) eq 'HASH';

    my $alert_id  = $alert->{alert_id};
    my $entity_id = $alert->{entity_id} // -1;
    exit 0 unless defined $alert_id;

    my $label;
    if ($entity_id == 4 && exists $FLOW_ALERTS{$alert_id}) {
        $label = $FLOW_ALERTS{$alert_id};
    } elsif (exists $OTHER_ALERTS{$alert_id}) {
        $label = $OTHER_ALERTS{$alert_id};
    } else {
        # Ignore non-blacklist/non-malware noise alerts
        exit 0;
    }

    my $cli_ip   = $alert->{cli_ip}   // '';
    my $cli_name = $alert->{cli_name} // '';
    my $srv_ip   = $alert->{srv_ip}   // '';
    my $srv_name = $alert->{srv_name} // '';
    my $srv_port = $alert->{srv_port} // '';
    my $info     = $alert->{info}     // '';
    my $score    = $alert->{score}    // '';

    # Extract nested JSON details if present (e.g. blacklist name, DNS/SNI info)
    my $extra = {};
    if (defined $alert->{json}) {
        if (ref($alert->{json}) eq 'HASH') {
            $extra = $alert->{json};
        } elsif (!ref($alert->{json}) && $alert->{json} =~ /^\s*\{/) {
            $extra = eval { decode_json($alert->{json}) } // {};
        }
    }

    my $bl_name = $extra->{blacklist_name}
               // $extra->{name}
               // ($extra->{alert_generation} && ref($extra->{alert_generation}) eq 'HASH'
                   ? $extra->{alert_generation}{blacklist_name} : undef)
               // '';
    $info = $extra->{info} // '' if $info eq '' && defined $extra->{info} && !ref($extra->{info});

    my $src = $cli_name ne '' && $cli_name ne $cli_ip ? "$cli_name ($cli_ip)" : $cli_ip;
    my $dst = $srv_name ne '' && $srv_name ne $srv_ip ? "$srv_name ($srv_ip)" : $srv_ip;
    $dst .= ":$srv_port" if $srv_port ne '' && $srv_port ne '0';

    $title = "SECURITY: $label";
    my @lines;
    push @lines, "Source: $src"          if $src ne '';
    push @lines, "Destination: $dst"     if $dst ne '';
    push @lines, "Host/Info: $info"      if $info ne '';
    push @lines, "Blacklist: $bl_name"   if $bl_name ne '';
    push @lines, "Risk score: $score"    if $score ne '';
    push @lines, "Inspect in ntopng -> Alerts immediately.";
    $body = join("\n", @lines);

    $dedup_key = md5_hex(join('|', $alert_id, $cli_ip, $srv_ip, $info));
}

# 5-minute deduplication per unique (alert, source, destination, info) tuple
if ($dedup_key ne '') {
    my $cache_dir = '/tmp/ntopng-ntfy-cache';
    mkdir $cache_dir unless -d $cache_dir;
    my $stamp = "$cache_dir/$dedup_key";
    my $now = time();
    if (-f $stamp) {
        my $mtime = (stat($stamp))[9] // 0;
        exit 0 if ($now - $mtime) < 300;
    }
    if (open my $fh, '>', $stamp) {
        print $fh "$now\n";
        close $fh;
    }
}

# Send critical/max priority notification to ntfy.sh without leaking topic to logs
my $url = "https://ntfy.sh/$topic";
exec(
    '/usr/bin/curl', '-fsS', '--max-time', '10',
    '-H', "Title: $title",
    '-H', 'Priority: 5',
    '-H', 'Tags: rotating_light,skull',
    '--data-binary', $body,
    $url,
);
