require "ice_cube/null_i18n"

module IceCube
  LOCALES_PATH = File.expand_path(File.join("..", "..", "config", "locales"), __dir__).freeze

  # rubocop:disable Naming/ConstantName
  I18n = begin
    require "i18n"
    ::I18n.load_path += Dir[File.join(LOCALES_PATH, "*.yml")]
    ::I18n
  rescue LoadError
    NullI18n.tap(&:config) # read now so non-main Ractors only see the frozen result
  end
  # rubocop:enable Naming/ConstantName
end
