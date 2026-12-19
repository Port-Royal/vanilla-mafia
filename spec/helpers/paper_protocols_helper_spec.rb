require "rails_helper"

RSpec.describe PaperProtocolsHelper do
  around { |example| I18n.with_locale(:ru) { example.run } }

  describe "#paper_number" do
    it "writes the extra points with the locale's separator and without trailing zeros" do
      expect([ 0.4, 1, 0.25, -0.5 ].map { |value| helper.paper_number(BigDecimal(value.to_s)) }).to eq([ "0,4", "1", "0,25", "-0,5" ])
    end

    it "rounds to the hundredths the protocol keeps" do
      expect(helper.paper_number(BigDecimal("0.125"))).to eq("0,13")
    end

    it "leaves none and zero blank" do
      expect([ nil, 0, BigDecimal("0.0") ].map { |value| helper.paper_number(value) }).to eq([ nil, nil, nil ])
    end
  end

  describe "#paper_role" do
    it "writes the letter of each role with one and nothing for a peaceful or unknown one" do
      expect(%w[sheriff don mafia peace].map { |code| helper.paper_role(code) } + [ helper.paper_role(nil) ]).to eq([ "Ш", "Д", "М", "", nil ])
    end
  end

  describe "#paper_shot" do
    it "writes the seat shot, an X for a miss and nothing for a night not played" do
      expect([ 7, :miss, nil ].map { |cell| helper.paper_shot(cell) }).to eq([ 7, "X", nil ])
    end
  end

  describe "#paper_left" do
    it "writes the seats that left, an X when nobody did and nothing for an undecided day" do
      expect([ [ 4, 2 ], [ 5 ], [], nil ].map { |left| helper.paper_left(left) }).to eq([ "4, 2", "5", "X", nil ])
    end
  end

  describe "#paper_date_parts" do
    it "splits the date into the blank's day, month and year" do
      expect(helper.paper_date_parts(Date.new(2025, 3, 7))).to eq([ "07", "03", 2025 ])
    end

    it "leaves an undated game's date blank" do
      expect(helper.paper_date_parts(nil)).to eq([ nil, nil, nil ])
    end
  end

  describe "#paper_revote_cell" do
    let(:candidate) { PaperProtocol::Candidate.new(seat: 4, nominated_by: nil, voters: [ 2, 6, 7 ]) }

    it "writes the seat, the count or the voters" do
      expect(%i[seat count voters].map { |field| helper.paper_revote_cell(candidate, field) }).to eq([ 4, 3, "2 6 7" ])
    end
  end

  describe "#paper_will" do
    let(:will) { ->(**parts) { PaperProtocol::Will.new(**{ sheriff: nil, wheel: nil, red: [], black: [], text: nil }.merge(parts)) } }
    let(:parts) { ->(html) { Nokogiri::HTML.fragment(html).children.map { |node| [ node["class"], node.text ] } } }

    it "writes each named part, then the text" do
      expect(parts.call(helper.paper_will(will.call(sheriff: 2, wheel: 7, red: [ 1, 6 ], black: [ 3 ], text: "план")))).to eq([
        [ "paper-will-part", "Ш 2" ], [ nil, " " ], [ "paper-will-part", "Р 7" ], [ nil, " " ], [ "paper-will-part", "К 1 6" ], [ nil, " " ],
        [ "paper-will-part", "Ч 3" ], [ nil, " " ], [ "paper-will-text", "план" ]
      ])
    end

    it "leaves out the parts the will does not name" do
      expect(parts.call(helper.paper_will(will.call(black: [ 3, 9 ])))).to eq([ [ "paper-will-part", "Ч 3 9" ] ])
    end

    it "leaves out a blank text" do
      expect(parts.call(helper.paper_will(will.call(red: [ 4 ], text: "")))).to eq([ [ "paper-will-part", "К 4" ] ])
    end

    it "writes an older will's text alone" do
      expect(parts.call(helper.paper_will(will.call(text: "234к")))).to eq([ [ "paper-will-text", "234к" ] ])
    end

    it "leaves a player without a will blank" do
      expect(helper.paper_will(nil)).to be_nil
    end
  end
end
