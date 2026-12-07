# frozen_string_literal: true

module DiscourseAi
  class MultisiteHash
    def initialize(id)
      @hash = Hash.new { |h, k| h[k] = {} }
      @id = id
      @pid = Process.pid
      @mutex = Mutex.new

      MessageBus.subscribe(channel_name) { |message| hashes[message.data] = {} }
    end

    def channel_name
      "/multisite-hash-#{@id}"
    end

    def current_db
      RailsMultisite::ConnectionManagement.current_db
    end

    def fetch(key)
      hashes[current_db][key] ||= yield
    end

    def [](key)
      hashes.dig(current_db, key)
    end

    def []=(key, val)
      hashes[current_db][key] = val
    end

    def flush!
      hashes[current_db] = {}
      MessageBus.publish(channel_name, current_db)
    end

    private

    def hashes
      pid = Process.pid
      if @pid != pid
        @mutex.synchronize do
          if @pid != pid
            @hash.clear
            @pid = pid
          end
        end
      end
      @hash
    end

    # TODO implement a GC so we don't retain too much memory
  end
end
