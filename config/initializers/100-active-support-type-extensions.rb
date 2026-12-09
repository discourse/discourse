# frozen_string_literal: true

Rails.application.config.to_prepare do
  ActiveModel::Type.register(:array, ActiveSupportTypeExtensions::Array)
  ActiveModel::Type.register(:boolean, ActiveSupportTypeExtensions::Boolean)
  ActiveModel::Type.register(:hash, ActiveSupportTypeExtensions::Hash)
  ActiveModel::Type.register(:json, ActiveSupportTypeExtensions::JSON)
  ActiveModel::Type.register(:symbol, ActiveSupportTypeExtensions::Symbol)
end
