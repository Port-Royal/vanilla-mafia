require "rails_helper"

# English is an available locale, so every Russian key the app defines needs an English twin, or the
# English pages show "translation missing". The twin may come from a gem (Avo and Rails ship English).
RSpec.describe "config/locales English completeness" do
  # Russian has the CLDR plural forms few and many; English has only one and other.
  let(:russian_only_plural) { /(?:\.|_)(?:few|many)\z/ }

  let(:russian_keys) do
    flatten = lambda do |hash, prefix|
      hash.flat_map do |key, value|
        path = prefix ? "#{prefix}.#{key}" : key.to_s
        value.is_a?(Hash) ? flatten.call(value, path) : [ path ]
      end
    end

    Rails.root.glob("config/locales/**/*.yml").sort.flat_map do |file|
      russian = YAML.load_file(file, aliases: true)["ru"]
      russian ? flatten.call(russian, nil) : []
    end
  end

  let(:missing) do
    russian_keys.uniq.grep_v(russian_only_plural).reject { |key| I18n.exists?(key, locale: :en, fallback: false) }
  end

  it "reads the Russian keys from the locale files" do
    expect(russian_keys).to include("news.index.title", "avo.save", "devise.failure.invalid")
  end

  it "has an English translation for every Russian key" do
    expect(missing).to be_empty, "Missing English translations: #{missing.join(', ')}"
  end
end
