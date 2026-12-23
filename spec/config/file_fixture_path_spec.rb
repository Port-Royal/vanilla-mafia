require "rails_helper"

# Evilution runs each mutation in a child whose working directory is not Rails.root, so a fixture path that only
# resolves from the project root raises ArgumentError there, and the crash is counted as a killed mutant.
RSpec.describe "spec fixture file paths", type: :model do # rubocop:disable RSpec/DescribeClass
  let(:outside_root) { Dir.mktmpdir }

  after { FileUtils.remove_entry(outside_root) }

  context "when the working directory is not the project root" do
    it "resolves file_fixture" do
      expect(Dir.chdir(outside_root) { file_fixture("selfie.jpg") }).to exist
    end

    it "resolves fixture_file_upload" do
      expect { Dir.chdir(outside_root) { fixture_file_upload("selfie.jpg", "image/jpeg") } }.not_to raise_error
    end
  end

  context "when a spec names a fixture by a path relative to the project root" do
    let(:relative_fixture_path) { /(?<!join\(|glob\()["']spec\/fixtures\// }
    let(:offending_lines) do
      Rails.root.glob("spec/**/*.rb").flat_map do |file|
        file.each_line.with_index(1).filter_map do |line, number|
          "#{file.relative_path_from(Rails.root)}:#{number}" if line.match?(relative_fixture_path)
        end
      end
    end

    it "finds none: use file_fixture or Rails.root.join" do
      expect(offending_lines).to be_empty
    end
  end
end
