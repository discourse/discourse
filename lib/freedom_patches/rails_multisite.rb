# frozen_string_literal: true

module RailsMultisite
  class ConnectionManagement
    def self.each_active_connection(&blk)
      if ENV["RAILS_DB"]
        blk.call(current_db)
      else
        each_connection(&blk)
      end
    end

    def self.safe_each_connection
      each_active_connection do |db|
        yield(db) if block_given?
      rescue PG::ConnectionBad, PG::UnableToSend, PG::ServerError
        break
      rescue => e
        STDERR.puts "URGENT: Failed to initialize site #{db}: " \
                      "#{e.class} #{e.message}\n#{e.backtrace.join("\n")}"
        # the show must go on, don't stop startup if multisite fails
      end
    end
  end

  class DiscoursePatches
    def self.config
      { db_lookup: lambda { |env| env["PATH_INFO"] == "/srv/status" ? "default" : nil } }
    end
  end
end
