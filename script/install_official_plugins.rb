#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"

SKIP = Set.new(%w[customer-flair poll]).freeze
CONCURRENCY = 8

official_plugins =
  JSON.parse(File.read(File.expand_path("../config/official_plugins.json", __dir__)))
plugins_dir = File.expand_path("../plugins", __dir__)
FileUtils.mkdir_p(plugins_dir)
git_write = ENV["GIT_WRITE"] && !ENV["GIT_WRITE"].empty?
shallow_clone = ENV["SHALLOW_CLONE"] == "1"

STDERR.puts "Allowing write to all repos!" if git_write

queue = Queue.new
official_plugins.each do |name|
  next if SKIP.include?(name)

  repo = "https://github.com/discourse/#{name}"
  dir = repo.split("/").last
  path = File.join(plugins_dir, dir)

  if Dir.exist?(path)
    STDOUT.puts "Skipping #{dir} cause it already exists!"
    next
  elsif File.exist?(path) || File.symlink?(path)
    abort("#{path} exists and is not a directory")
  end

  repo = "#{repo.gsub("https://github.com/", "git@github.com:")}.git" if git_write
  queue << [repo, dir, path]
end

clone_flags = ["--quiet"]
clone_flags.push("--depth=1", "--single-branch") if shallow_clone

failures = []
mutex = Mutex.new

threads =
  Array.new([CONCURRENCY, queue.size].min) do
    Thread.new do
      loop do
        repo, dir, path =
          begin
            queue.pop(true)
          rescue ThreadError
            break
          end

        attempts = 1
        begin
          STDOUT.puts("Cloning '#{repo}' to '#{path}'...")
          tmp_dir = Dir.mktmpdir(".clone-#{dir}-", plugins_dir)
          begin
            clone_target = File.join(tmp_dir, dir)
            system("git", "clone", *clone_flags, repo, clone_target, exception: true)
            if Dir.exist?(path)
              STDOUT.puts "Skipping #{dir} cause it already exists!"
            elsif File.exist?(path) || File.symlink?(path)
              STDERR.puts "#{path} exists and is not a directory"
              mutex.synchronize { failures << repo }
            else
              begin
                File.rename(clone_target, path)
              rescue Errno::EEXIST, Errno::ENOTEMPTY, Errno::ENOTDIR
                if Dir.exist?(path)
                  STDOUT.puts "Skipping #{dir} cause it already exists!"
                else
                  STDERR.puts "#{path} exists and is not a directory"
                  mutex.synchronize { failures << repo }
                end
              end
            end
          ensure
            FileUtils.rm_rf(tmp_dir)
          end
        rescue StandardError
          if attempts >= 3
            mutex.synchronize { failures << repo }
            next
          end

          STDOUT.puts "Failed to clone #{repo}... trying again..."
          attempts += 1
          retry
        end
      end
    end
  end

threads.each(&:join)

if failures.any?
  failures.each { |repo| STDOUT.puts "Failed to clone #{repo}" }
  exit 1
end
