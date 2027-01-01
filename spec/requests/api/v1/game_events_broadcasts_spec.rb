require "rails_helper"

# The API writes through the same shared code as the web live protocol, so the overlay hears exactly the same; and
# nothing of the journal or the roles reaches the public GameProtocolChannel while roles are hidden.
RSpec.describe "API v1: overlay broadcasts of journal writes" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }
  let_it_be(:roles) { %w[don sheriff peace].map { |code| create(:role, code:) } }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:hide_roles) { false }
  let(:web_game) { seated_game }
  let(:api_game) { seated_game }
  let(:sent) { Hash.new { |hash, game_id| hash[game_id] = [] } }
  let(:base) { { action_id: "a1", phase: "day", day_number: 1, actor_seat: nil, target_seats: [], text: nil, metadata: {} } }
  let(:batches) do
    [
      [ base.merge(client_id: "c1", kind: "deal", phase: "deal", day_number: 0),
        base.merge(client_id: "c2", kind: "roles", phase: "deal", day_number: 0, metadata: { roles: { "1" => "don", "2" => "sheriff", "3" => "peace", "4" => "peace" } }) ],
      [ base.merge(client_id: "c3", action_id: "a2", kind: "nominate", actor_seat: 1, target_seats: [ 3 ]) ],
      [ base.merge(client_id: "c4", action_id: "a3", kind: "foul", target_seats: [ 1 ]) ],
      [ base.merge(client_id: "c5", action_id: "a4", kind: "shot", phase: "night", target_seats: [ 3 ]),
        base.merge(client_id: "c6", action_id: "a4", kind: "don_check", phase: "night", actor_seat: 1, target_seats: [ 2 ], metadata: { result: "sheriff" }),
        base.merge(client_id: "c7", action_id: "a4", kind: "sheriff_check", phase: "night", actor_seat: 2, target_seats: [ 1 ], metadata: { result: "black" }) ],
      [ base.merge(client_id: "c8", action_id: "a5", kind: "player_left", phase: "night", target_seats: [ 3 ], metadata: { reason: "killed" }) ],
      [ base.merge(client_id: "c9", action_id: "a6", kind: "best_move", day_number: 2, actor_seat: 3, target_seats: [ 1, 2, 4 ]) ],
      [ base.merge(client_id: "c10", action_id: "a7", kind: "will", day_number: 2, actor_seat: 3, metadata: { sheriff: 2, wheel: nil, red: [], black: [ 1 ] }) ],
      [ base.merge(client_id: "c11", action_id: "a8", kind: "claim", day_number: 2, actor_seat: 2, metadata: { role: "sheriff", speech_seat: 2 }) ]
    ]
  end
  let(:finish) { [ base.merge(client_id: "c12", action_id: "a9", kind: "game_finished", day_number: 2, metadata: { result: "mafia_victory" }) ] }
  let(:web_sent) { sent[web_game.id] }
  let(:api_sent) { sent[api_game.id] }

  def seated_game
    create(:game, hide_roles:).tap do |game|
      (1..4).each { |seat| create(:game_participation, game:, seat:, role_code: nil) }
    end
  end

  def write_through_web(events)
    post live_events_judge_protocol_path(web_game), params: { events:, writer_id: "web-writer-1" }, as: :json
  end

  def write_through_api(events)
    post events_api_v1_game_path(api_game.slug), params: { rules_version: GameProtocolEvent::RULES_VERSION, events: },
                                                 headers: { "Authorization" => "Bearer #{api_token.value}" }, as: :json
  end

  def delete_through_web(action_id)
    delete live_event_judge_protocol_path(web_game, action_id), params: { writer_id: "web-writer-1" }, as: :json
  end

  def delete_through_api(action_id)
    delete action_api_v1_game_path(api_game.slug, action_id), params: { rules_version: GameProtocolEvent::RULES_VERSION },
                                                               headers: { "Authorization" => "Bearer #{api_token.value}" }
  end

  def play(steps, through:)
    steps.each do |step|
      step.is_a?(String) ? send(:"delete_through_#{through}", step) : send(:"write_through_#{through}", step)
      raise "step #{step.inspect} through #{through} answered #{response.status} #{response.body}" unless response.successful?
    end
  end

  before do
    sign_in judge
    allow(GameProtocolChannel).to receive(:broadcast_to) { |game, payload| sent[game.id] << payload }
  end

  [ false, true ].each do |hidden|
    context "with hide_roles #{hidden}" do
      let(:hide_roles) { hidden }
      let(:steps) { batches + [ "a8", "a7" ] + [ finish ] }

      before do
        play(steps, through: :web)
        play(steps, through: :api)
      end

      it "sends the overlay what the same web writes send" do
        expect(api_sent).to eq(web_sent)
      end

      it "sends the overlay something" do
        expect(api_sent).not_to be_empty
      end
    end
  end

  context "while roles are hidden" do
    let(:hide_roles) { true }
    let(:public_scopes) { %w[nominees shots fouls participation phase] }
    let(:journal_keys) { %i[client_id action_id kind text metadata events journal role_code checks writer] }

    before { play(batches + [ "a8", "a7", "a6" ], through: :api) }

    it "sends only the public scopes" do
      expect(api_sent.pluck(:scope).uniq - public_scopes).to eq([])
    end

    it "sends no role" do
      expect(api_sent.select { |payload| payload[:field] == "role_code" }).to eq([])
    end

    it "sends no event or journal field" do
      expect(api_sent.flat_map(&:keys).uniq & journal_keys).to eq([])
    end

    it "sends the night and the seat of a shot, nothing else" do
      expect(api_sent.select { |payload| payload[:scope] == "shots" }.flat_map { |payload| payload[:shots] }.flat_map(&:keys).uniq).to eq(%i[night target_seat])
    end
  end

  context "when the API finishes a game with hidden roles" do
    let(:hide_roles) { true }

    before { play(batches + [ finish ], through: :api) }

    it "reveals the roles, as the web finish does" do
      expect(api_sent.select { |payload| payload[:field] == "role_code" }.pluck(:seat, :value))
        .to eq([ [ 1, "don" ], [ 2, "sheriff" ], [ 3, "peace" ], [ 4, "peace" ] ])
    end
  end
end
