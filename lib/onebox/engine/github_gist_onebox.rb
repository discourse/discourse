# frozen_string_literal: true

require_relative "../mixins/github_api"

module Onebox
  module Engine
    class GithubGistOnebox
      include Engine
      include LayoutSupport
      include JSON
      include Onebox::Mixins::GithubApi

      MAX_FILES = 3

      matches_domain("gist.github.com")
      always_https

      def self.matches_path(path)
        path.match?(%r{^/[\w\-]+/[a-f0-9]+(/|$)})
      end

      def url
        "https://api.github.com/gists/#{match[:sha]}"
      end

      def self.priority
        110 # overlaps with GithubRepoOnebox
      end

      private

      def data
        @data ||= {
          title: "gist.github.com",
          link: link,
          repository: "gist.github.com/#{URI(link).path.split("/")[1]}",
          layout_class: "github-onebox",
          gist_files: gist_files.take(MAX_FILES),
          truncated_files?: truncated_files?,
          i18n: i18n,
        }
      end

      def i18n
        {
          header: {
            gist: I18n.t("onebox.github.header.gist"),
          },
          truncated_file: I18n.t("onebox.github.truncated_file"),
          more_than_three_files: I18n.t("onebox.github.more_than_three_files"),
          show_original: I18n.t("onebox.github.show_original"),
        }
      end

      def truncated_files?
        gist_files.size > MAX_FILES
      end

      def gist_files
        return [] unless gist_api

        @gist_files ||= gist_api["files"].values.map { |file_json| GistFile.new(file_json) }
      end

      def gist_api
        @raw ||= raw.clone
      rescue OpenURI::HTTPError
        # The Gist API rate limit of 60 requests per hour was reached.
        nil
      end

      def match
        @match ||= @url.match(%r{gist\.github\.com/([^/]+/)?(?<sha>[0-9a-f]+)})
      end

      class GistFile
        attr_reader :filename
        attr_reader :language

        MAX_LINES = 10

        def initialize(json)
          @json = json
          @filename = @json["filename"]
          @language = @json["language"]
        end

        def content
          Onebox::Helpers
            .slice_lines(text, from: 1, to: MAX_LINES)
            .map { |line| line.delete_suffix("\n") }
            .join("\n")
        end

        def truncated?
          Onebox::Helpers.count_lines(text) > MAX_LINES
        end

        private

        def text
          @text ||=
            begin
              last = @json["content"].rindex(/[^\n]/)
              last ? @json["content"][0..last] : ""
            end
        end
      end
    end
  end
end
