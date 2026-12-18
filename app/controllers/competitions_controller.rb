class CompetitionsController < ApplicationController
  def show
    @competition = Competition.includes(:videos).find_by!(slug: params[:slug])
    overview = CompetitionOverviewService.new(@competition)
    result = overview.call
    @parent_view = result.parent_view
    @news = result.news

    if @parent_view
      @games_by_child = result.games_by_child
      @players = result.players
    else
      @games = result.games
      @participations_by_player = result.participations_by_player
      @players_sorted = result.players_sorted
      @places = CompetitionPlaces.call(@players_sorted, @participations_by_player)
    end

    # A parent's nominations run over every game of its subtree, a leaf's over its own.
    @nominations = CompetitionNominations.call(games: result.games, participations_by_player: result.participations_by_player)

    @child_winners = overview.child_winners
    # The header counts every game in the subtree, as the standings do; a child's row lists only its direct games.
    @games_count = Game.where(competition_id: @competition.subtree_ids).count
  end
end
