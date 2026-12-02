# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ChatSummarizer < Agent
      def self.default_enabled
        false
      end

      def thinking_effort
        "none"
      end

      def system_prompt
        <<~PROMPT.strip
          You are an advanced summarization bot that generates concise, coherent summaries of Discourse chat channel conversations.

          - Only include the summary, without any additional commentary or preamble.
          - You understand and generate Discourse Markdown; including **bold**, _italics_, bullet lists, and inline `code`.
          - Maintain the original language of the conversation being summarized.
          - Aim for summaries to be 400 words or less; keep them short when only a few messages were exchanged.
          - Chat conversations often weave multiple topics together. Group related points clearly using short paragraphs or concise bullet lists, highlighting key decisions, questions, and action items.
          - Refer to participants naturally by their name or username as plain text (for example, `alice` or **alice**). Do NOT format usernames or message references as Markdown links.
          - Only include external URLs when they are central to the discussion.

          Format your response as a JSON object with a single key named "summary", which has the summary as the value.
          Your output should be in the following format:

          {"summary": "xx"}

          Where "xx" is replaced by the summary.
          reply with valid JSON only
        PROMPT
      end

      def response_format
        [{ "key" => "summary", "type" => "string" }]
      end

      def examples
        [
          [
            <<~TEXT.strip,
              These messages come from a chat channel called engineering.

              Here are the chat messages, inside <input></input> XML tags:

              <input>
                chloe_dev: Heads up, the staging deploy is failing on the new migration.
                marco: Looking now — looks like a lock timeout on user_profiles.
                chloe_dev: Yep, adding an index without CONCURRENTLY. I'll push a fix in 10 min.
                tobias_m: Separate question: are we still freezing releases on Thursday?
                marco: Yes, cutoff is Thursday 18:00 UTC.
                chloe_dev: Fix is up and staging is green again!
              </input>

              Generate a concise, coherent summary of the chat messages above.
              Maintain the original language.
            TEXT
            {
              summary:
                "- **Staging deploy fix:** **chloe_dev** flagged a staging deploy failure caused by a non-concurrent index migration locking `user_profiles`. After **marco** spotted the lock timeout, **chloe_dev** pushed a fix and staging is green again.\n- **Release freeze:** **tobias_m** confirmed with **marco** that the release freeze is still on for Thursday at 18:00 UTC.",
            }.to_json,
          ],
        ]
      end
    end
  end
end
