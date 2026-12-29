# frozen_string_literal: true
module DiscourseAi
  module Agents
    module ArtifactUpdateStrategies
      class InvalidFormatError < StandardError
      end

      class Base
        attr_reader :post,
                    :user,
                    :artifact,
                    :artifact_version,
                    :base_version,
                    :instructions,
                    :llm,
                    :cancel_manager,
                    :execution_context

        def initialize(
          llm:,
          post:,
          user:,
          artifact:,
          artifact_version:,
          instructions:,
          base_version: nil,
          cancel_manager: nil,
          execution_context: nil
        )
          @llm = llm
          @post = post
          @user = user
          @artifact = artifact
          @artifact_version = artifact_version
          @base_version = base_version
          @instructions = instructions
          @cancel_manager = cancel_manager
          @execution_context = execution_context
        end

        # Pass `base_version` to reject the edit if another writer saved a version meanwhile.
        def apply(&progress)
          content = apply_changes(parse_changes(generate_changes(&progress)))
          artifact.create_new_version(base_version:, change_description: instructions, **content)
        end

        def storage_api
          if @artifact.metadata.is_a?(Hash) && @artifact.metadata["requires_storage"]
            DiscourseAi::Agents::Tools::CreateArtifact.storage_api
          end
        end

        private

        def generate_changes(&progress)
          response = +""
          llm.generate(
            build_prompt,
            user: user,
            cancel_manager: cancel_manager,
            execution_context:,
          ) do |partial|
            next if !partial.is_a?(String)

            progress.call(partial) if progress
            response << partial
          end
          response
        end

        def build_prompt
          # To be implemented by subclasses
          raise NotImplementedError
        end

        def parse_changes(response)
          # To be implemented by subclasses
          raise NotImplementedError
        end

        def apply_changes(changes)
          # To be implemented by subclasses
          raise NotImplementedError
        end
      end
    end
  end
end
