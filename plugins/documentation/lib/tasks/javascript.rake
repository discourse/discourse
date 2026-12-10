# frozen_string_literal: true

task "javascript:update_constants" => :environment do
  write_template(
    "../plugins/documentation/assets/javascripts/discourse/lib/constants.js",
    "update_constants",
    <<~JS,
      export const MAX_SECTION_DEPTH = #{Documentation::Index::MAX_SECTION_DEPTH};
      export const MAX_SECTIONS = #{Documentation::Index::MAX_SECTIONS};
      export const MAX_LINKS_PER_SECTION = #{Documentation::Index::MAX_LINKS_PER_SECTION};
    JS
  )
end
