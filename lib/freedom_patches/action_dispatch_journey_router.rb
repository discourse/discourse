# frozen_string_literal: true

# ActionDispatch::Journey::GTG::TransitionTable#move slices growing prefixes on
# every `.`, `/`, and `?` separator for routes with non-default regexp or glob
# constraints, causing O(separators * length) CPU and allocation growth during
# both HTTP dispatch and Rails.application.routes.recognize_path.
#
# Rejecting paths with more than MAX_SEPARATORS separators from Journey's
# anchored DFA bounds route recognition work without maintaining a complex
# fork of Journey's GTG simulator. Typical Discourse URLs stay well below 64
# separators. Remove this patch once upstream Rails fixes Journey's quadratic
# regexp matching in GTG::TransitionTable#move.
module FreedomPatches
  module ActionDispatchJourneyRouter
    MAX_SEPARATORS = 64
    private_constant :MAX_SEPARATORS

    private

    def filter_routes(path)
      if path.bytesize > MAX_SEPARATORS &&
           (path.valid_encoding? ? path.count("/.?") : path.b.count("/.?")) > MAX_SEPARATORS
        return []
      end

      super
    end
  end
end

ActionDispatch::Journey::Router.prepend(FreedomPatches::ActionDispatchJourneyRouter)
