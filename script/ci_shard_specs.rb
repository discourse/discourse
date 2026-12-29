#!/usr/bin/env ruby
# frozen_string_literal: true

shards = Integer(ARGV[0])
index = Integer(ARGV[1]) - 1
raise ArgumentError, "invalid shard index" if shards < 1 || index < 0 || index >= shards

buckets = Array.new(shards) { [] }
loads = Array.new(shards, 0)

STDIN
  .read
  .split("\0")
  .sort_by { |file| [-File.size(file), file] }
  .each do |file|
    bucket = loads.each_index.min_by { |i| [loads[i], i] }
    buckets[bucket] << file
    loads[bucket] += File.size(file)
  end

buckets[index].sort.each { |file| print file, "\0" }
