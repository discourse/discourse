# frozen_string_literal: true
#
# Chat streaming APIs are a bit slow, this ensures we properly buffer results
# and stream as quickly as possible.
#
# While the bot works it keeps the typing indicator alive, and when tools are
# tracked it shows what the bot is doing in a status line that the answer
# replaces once it starts.

module DiscourseAi
  module AiBot
    class ChatStreamer
      # Typing presence expires after PresenceChannel::DEFAULT_TIMEOUT (60s)
      # unless it is refreshed.
      PRESENCE_REFRESH_SECONDS = 30

      attr_reader :reply,
                  :guardian,
                  :thread_id,
                  :force_thread,
                  :in_reply_to_id,
                  :channel,
                  :cancel_manager

      def initialize(
        message:,
        channel:,
        guardian:,
        thread_id:,
        in_reply_to_id:,
        force_thread:,
        cancel_manager: nil,
        allow_reply: nil
      )
        @message = message
        @channel = channel
        @guardian = guardian
        @thread_id = thread_id
        @force_thread = force_thread
        @in_reply_to_id = in_reply_to_id
        @cancel_manager = cancel_manager
        @allow_reply = allow_reply

        @queue = Queue.new
        @presence_lock = Mutex.new

        start_typing

        db = RailsMultisite::ConnectionManagement.current_db
        @worker_thread =
          Thread.new { RailsMultisite::ConnectionManagement.with_connection(db) { run } }
      end

      def <<(partial)
        return if partial.to_s.empty?
        # we throw away leading spaces before the answer starts, by design
        return if partial.to_s.blank? && (!@reply || @tool_status) && @leading_buffer.blank?

        @streamed_text = true
        @ends_with_paragraph_break = partial.to_s.end_with?("\n\n")

        if @reply && !@tool_status
          # typing may have come back while a tool ran after the answer started
          stop_typing
          @queue << partial
          return
        end

        @leading_buffer = "#{@leading_buffer}#{partial}"
        return if @leading_buffer.blank?

        stop_typing
        if @reply
          # The answer replaces the status line it was waiting behind.
          @tool_status = nil
          @queue << [:replace, @leading_buffer]
        else
          create_reply(@leading_buffer)
        end
        @leading_buffer = nil
      end

      # Adds text as its own paragraph after anything already streamed.
      def paragraph(text)
        separator = @streamed_text && !@ends_with_paragraph_break ? "\n\n" : ""
        self << "#{separator}#{text}"
      end

      # Shows what the bot is doing as its tools run.
      def track_tools(context)
        context.tool_started_callback = ->(tool) { tool_started(tool.summary) }
        context.tool_progress_callback = ->(tool, progress) do
          long_running_progress(progress) if tool.class.long_running?
        end
      end

      # Before the answer starts, shows the tool in a status line the answer
      # replaces. Once the answer has started, the typing indicator comes back
      # instead, so the answer isn't interrupted.
      def tool_started(text)
        return if text.blank?

        status = text.strip.gsub(/[\\`*_\[\]]/) { |character| "\\#{character}" }
        line = "_#{I18n.t("discourse_ai.ai_bot.tool_status", status:)}_"

        if !@reply
          create_reply(line)
          @tool_status = line
        elsif @tool_status
          return if @tool_status == line
          @tool_status = line
          @queue << [:replace, line]
        else
          start_typing
        end
      end

      # A tool that can take minutes says so once, so the reply doesn't look
      # stalled, even if the answer has already started.
      def long_running_progress(text)
        return if @long_running_shown || text.blank?

        @long_running_shown = true
        line = "_#{text.strip}_"

        if @tool_status
          @tool_status = line
          @queue << [:replace, line]
        else
          paragraph("#{line}\n\n")
        end
      end

      def stop_typing
        @presence_lock.synchronize do
          next if !@client_id

          leave_presence(@client_id)
          @client_id = nil
        end
      end

      # Finishes the reply. A reply that only ever showed a status line says
      # that the bot is waiting for approval, or is removed when there's
      # nothing to say.
      def done(pending_approvals: 0)
        if @reply && @tool_status
          @tool_status = nil
          if pending_approvals > 0
            @queue << [:replace, I18n.t("discourse_ai.ai_bot.tool_pending_approval")]
          else
            @remove_reply = true
          end
        end

        @queue << :done
        @worker_thread.join
        stop_typing

        if @reply
          if publishing_allowed?
            ChatSDK::Message.stop_stream(message_id: @reply.id, guardian: @guardian)
            remove_reply if @remove_reply
          else
            @reply.update_columns(streaming: false)
            remove_reply(guardian: Discourse.system_user.guardian)
          end
        end

        @reply
      end

      private

      def create_reply(message)
        return if !publishing_allowed?

        @reply =
          ChatSDK::Message.create(
            raw: message,
            channel_id: channel.id,
            thread_id: thread_id,
            guardian: guardian,
            force_thread: force_thread,
            in_reply_to_id: in_reply_to_id,
            enforce_membership: !channel.direct_message_channel?,
          )

        ChatSDK::Message.start_stream(message_id: @reply.id, guardian: @guardian)

        if trailing = message.scan(/\s*\z/).first
          @queue << trailing
        end
      end

      def run
        done = false
        while !done
          popped = @queue.pop(timeout: PRESENCE_REFRESH_SECONDS)
          if popped.nil?
            refresh_typing
            next
          end

          items = [popped]
          begin
            loop { items << @queue.pop(true) }
          rescue ThreadError
          end

          if (done_index = items.index(:done))
            done = true
            items = items.first(done_index)
          end

          flush(items)
          if @typing_refreshed_at && Time.now - @typing_refreshed_at >= PRESENCE_REFRESH_SECONDS
            refresh_typing
          end
        end
      end

      def flush(items)
        buffer = +""
        items.each do |item|
          if item.is_a?(Array) && item.first == :replace
            append(buffer)
            buffer = +""
            replace(item.last)
          else
            buffer << item
          end
        end
        append(buffer)
      end

      def append(text)
        return if text.empty? || !publishing_allowed?

        streaming = ChatSDK::Message.stream(message_id: reply.id, raw: text, guardian: guardian)
        cancel! if !streaming
      end

      def replace(text)
        return if !publishing_allowed?

        # Stopping the reply in chat ends the turn, as it does while text streams.
        return cancel! if !@reply.reload.streaming

        Chat::UpdateMessage.call(
          guardian: guardian,
          params: {
            message_id: @reply.id,
            message: text,
            channel_id: @reply.chat_channel_id,
          },
          options: {
            strip_whitespaces: false,
          },
        )
        Chat::Publisher.publish_edit!(@reply.chat_channel, @reply.reload)
      end

      def publishing_allowed?
        return false if @publishing_denied
        return true if !@allow_reply || @allow_reply.call

        @publishing_denied = true
        cancel!
        false
      end

      def cancel!
        @cancel_manager&.cancel!
      end

      def remove_reply(guardian: @guardian)
        Chat::TrashMessage.call(
          guardian:,
          params: {
            message_id: @reply.id,
            channel_id: @reply.chat_channel_id,
          },
        )
        @reply = nil
      end

      def start_typing
        @presence_lock.synchronize do
          next if @client_id

          @client_id = join_presence
          @typing_refreshed_at = Time.now
        end
      end

      # Joins with a fresh client before leaving with the old one, so the
      # indicator never drops.
      def refresh_typing
        @presence_lock.synchronize do
          next if !@client_id

          previous_client_id = @client_id
          @client_id = join_presence
          @typing_refreshed_at = Time.now
          leave_presence(previous_client_id)
        end
      rescue => e
        # A missed refresh only hides the typing indicator, so it must not end the reply.
        Discourse.warn_exception(e, message: "Failed to refresh the AI bot typing indicator")
      end

      def join_presence
        ChatSDK::Channel.start_reply(
          channel_id: @message.chat_channel_id,
          guardian: @guardian,
          thread_id: @thread_id,
        )
      end

      def leave_presence(client_id)
        ChatSDK::Channel.stop_reply(
          channel_id: @message.chat_channel_id,
          client_id: client_id,
          guardian: @guardian,
          thread_id: @thread_id,
        )
      end
    end
  end
end
