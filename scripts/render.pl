#!/usr/bin/env perl
use strict;
use warnings;
use utf8;

use JSON::PP qw(decode_json);

binmode STDERR, ':encoding(UTF-8)';

if (@ARGV != 5) {
  die "usage: render.pl MODE GROUP_BY GITHUB_ACTIONS COUNT_FILE JSON_FILE\n";
}

my ($mode, $group_by, $github_actions, $count_file, $json_file) = @ARGV;
if ($mode !~ /^(default|count|name-only|json)$/) {
  die "unsupported output mode: $mode\n";
}

open my $json_fh, '<:raw', $json_file or die "cannot read JSON output: $!\n";
my $json_bytes = do { local $/; <$json_fh> };
close $json_fh;

my $result = eval { decode_json($json_bytes) };
if ($@ || ref $result ne 'HASH') {
  die "gh-pr-todo did not produce a valid JSON result\n";
}

my $todos = $result->{todos};
my $count = $result->{count};
if (!defined $count || "$count" !~ /^(0|[1-9][0-9]*)$/ || ref $todos ne 'ARRAY') {
  die "gh-pr-todo JSON result is missing a valid count or todos array\n";
}
if ($count != scalar @$todos) {
  die "gh-pr-todo JSON count does not match the todos array\n";
}

for my $todo (@$todos) {
  if (ref $todo ne 'HASH') {
    die "gh-pr-todo JSON todo entries must be objects\n";
  }
  for my $field (qw(type severity path comment)) {
    if (!defined $todo->{$field} || ref $todo->{$field}) {
      die "gh-pr-todo JSON todo entry is missing a valid $field\n";
    }
  }
  if (!defined $todo->{line} || ref $todo->{line} || "$todo->{line}" !~ /^(0|[1-9][0-9]*)$/) {
    die "gh-pr-todo JSON todo entry is missing a valid line\n";
  }
  if ($todo->{severity} !~ /^(notice|warning|error)$/) {
    die "gh-pr-todo JSON todo entry has an unsupported severity\n";
  }
}

open my $count_fh, '>', $count_file or die "cannot write todo count: $!\n";
print {$count_fh} $count;
close $count_fh;

if ($mode eq 'json') {
  binmode STDOUT;
  print $json_bytes;
  exit 0;
}

binmode STDOUT, ':encoding(UTF-8)';

sub sanitize_terminal_control_characters {
  my ($text) = @_;
  return $text if $text !~ /[\x00-\x1f\x7f\x80-\x9f]/;

  my $sanitized = '';
  for my $char (split //, $text) {
    my $codepoint = ord $char;
    if ($codepoint == 7) {
      $sanitized .= '\\a';
    } elsif ($codepoint == 8) {
      $sanitized .= '\\b';
    } elsif ($codepoint == 9) {
      $sanitized .= '\\t';
    } elsif ($codepoint == 10) {
      $sanitized .= '\\n';
    } elsif ($codepoint == 11) {
      $sanitized .= '\\v';
    } elsif ($codepoint == 12) {
      $sanitized .= '\\f';
    } elsif ($codepoint == 13) {
      $sanitized .= '\\r';
    } elsif ($codepoint < 0x20 || $codepoint == 0x7f) {
      $sanitized .= sprintf '\\x%02x', $codepoint;
    } elsif ($codepoint >= 0x80 && $codepoint <= 0x9f) {
      $sanitized .= sprintf '\\u%04x', $codepoint;
    } else {
      $sanitized .= $char;
    }
  }
  return $sanitized;
}

sub escape_workflow_command_prefixes {
  my ($text) = @_;
  $text =~ s/##\[/#%23[/g;
  if ($text =~ /\A(\p{White_Space}*)::/s) {
    substr($text, length $1, 2) = ':%3A';
  }
  return $text;
}

sub sanitize_terminal_text {
  my ($text, $escape_workflow_commands) = @_;
  my $sanitized = sanitize_terminal_control_characters($text);
  if ($escape_workflow_commands) {
    return escape_workflow_command_prefixes($sanitized);
  }
  return $sanitized;
}

sub escape_workflow_message {
  my ($text) = @_;
  $text =~ s/%/%25/g;
  $text =~ s/\r/%0D/g;
  $text =~ s/\n/%0A/g;
  return $text;
}

sub escape_workflow_property {
  my ($text) = @_;
  $text = escape_workflow_message($text);
  $text =~ s/:/%3A/g;
  $text =~ s/,/%2C/g;
  return $text;
}

sub print_flat {
  my ($items, $escape_workflow_commands) = @_;
  for my $todo (@$items) {
    print '* ' . sanitize_terminal_text($todo->{path}, $escape_workflow_commands) . ':' . $todo->{line} . "\n";
    print '  ' . sanitize_terminal_text($todo->{comment}, $escape_workflow_commands) . "\n\n";
  }
}

sub print_grouped_by_file {
  my ($items, $escape_workflow_commands) = @_;
  my %files;
  my $max_line_number_length = 0;

  for my $todo (@$items) {
    push @{ $files{ $todo->{path} } }, $todo;
    my $line_length = length "$todo->{line}";
    $max_line_number_length = $line_length if $line_length > $max_line_number_length;
  }

  for my $filename (sort keys %files) {
    print '* ' . sanitize_terminal_text($filename, $escape_workflow_commands) . "\n";
    for my $todo (@{ $files{$filename} }) {
      my $line = "$todo->{line}";
      print '  ' . (' ' x ($max_line_number_length - length $line)) . $line . ': '
        . sanitize_terminal_text($todo->{comment}, $escape_workflow_commands) . "\n";
    }
    print "\n";
  }
}

sub print_grouped_by_type {
  my ($items, $escape_workflow_commands) = @_;
  my %types;

  for my $todo (@$items) {
    push @{ $types{ $todo->{type} } }, $todo;
  }

  for my $type (sort keys %types) {
    print '[' . sanitize_terminal_text($type, $escape_workflow_commands) . "]\n";
    print_flat($types{$type}, $escape_workflow_commands);
  }
}

sub print_todos {
  my ($items, $grouping, $escape_workflow_commands) = @_;
  if ($grouping eq 'file') {
    print_grouped_by_file($items, $escape_workflow_commands);
  } elsif ($grouping eq 'type') {
    print_grouped_by_type($items, $escape_workflow_commands);
  } else {
    print_flat($items, $escape_workflow_commands);
  }
}

sub print_workflow_commands {
  my ($items) = @_;
  for my $todo (@$items) {
    print '::' . $todo->{severity}
      . ' file=' . escape_workflow_property($todo->{path})
      . ',line=' . $todo->{line}
      . ',title=' . escape_workflow_property($todo->{type})
      . '::' . escape_workflow_message($todo->{comment}) . "\n";
  }
}

my $escape_workflow_commands = $github_actions eq 'true' ? 1 : 0;

if ($mode eq 'count') {
  print "$count\n";
} elsif ($mode eq 'name-only') {
  my %files;
  for my $todo (@$todos) {
    $files{ $todo->{path} } = 1;
  }
  for my $filename (sort keys %files) {
    print sanitize_terminal_text($filename, $escape_workflow_commands) . "\n";
  }
} else {
  print "\x{2714} Fetching PR diff...\n";
  if (@$todos == 0) {
    print "\nNo TODO-style comments found in the diff.\n";
  } else {
    print "\nFound $count TODO-style comment(s)\n\n";
    print_todos($todos, $group_by, $escape_workflow_commands);
    if ($escape_workflow_commands) {
      print_workflow_commands($todos);
    }
  }
}
