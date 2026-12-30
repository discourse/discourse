# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseWorkflows
      class Credentials < PageObjects::Pages::Base
        def visit_index
          page.visit("/admin/plugins/discourse-workflows/credentials")
          self
        end

        def has_credential?(name)
          page.has_css?("td", text: name)
        end

        def has_no_credentials?
          page.has_css?(".workflows-empty-state")
        end

        def click_add_credential
          find(
            ".workflows-empty-state .btn-primary, .workflows-admin-table__toolbar .btn-primary",
          ).click
          self
        end

        def fill_credential_name(name)
          find(".d-modal input[name='name']").fill_in(with: name)
          self
        end

        def select_credential_type(type)
          PageObjects::Components::FormKit
            .new(".d-modal .form-kit")
            .field("credential_type")
            .select(type)
          self
        end

        def fill_credential_field(name, value)
          find(".d-modal input[name='#{name}']").fill_in(with: value)
          self
        end

        def submit_credential_modal
          find(".d-modal .btn-primary[type='submit']").click
          self
        end
      end
    end
  end
end
