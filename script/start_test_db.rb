#!/usr/bin/env ruby
# frozen_string_literal: true

BIN = "/usr/lib/postgresql/#{ENV["PG_MAJOR"]}/bin"
DATA = "/tmp/test_data/pg"

def run(*args)
  system(*args, exception: true)
end

should_setup = true
should_run = true
should_exec = false
while a = ARGV.pop
  if a == "--skip-setup"
    should_setup = false
  elsif a == "--skip-run"
    should_run = false
  elsif a == "--exec"
    should_exec = true
  else
    raise "Unknown argument #{a}"
  end
end

if should_setup
  run "rm -rf #{DATA}"
  run "mkdir -p #{DATA}"

  initdb_args = ["#{BIN}/initdb", "-D", DATA]
  if IO.popen(["#{BIN}/initdb", "--help"], &:read).include?("--no-data-checksums")
    initdb_args << "--no-data-checksums"
  end
  run(*initdb_args)

  File.open("#{DATA}/postgresql.conf", "a") { |f| f.write(<<~CONF) }
    fsync = off
    synchronous_commit = off
    full_page_writes = off
    wal_level = minimal
    max_wal_senders = 0
    shared_buffers = 500MB
    jit = off
    autovacuum = off
    track_counts = off
    work_mem = 64MB
    CONF
end

if should_exec
  exec "#{BIN}/postgres -D #{DATA}"
elsif should_run
  run "#{BIN}/pg_ctl -D #{DATA} start"
end
