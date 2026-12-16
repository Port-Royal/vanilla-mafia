class Avo::Resources::CompetitionVideo < Avo::BaseResource
  self.title = :id
  self.visible_on_sidebar = false

  def fields
    field :id, as: :id
    field :competition, as: :belongs_to
    field :position, as: :number, sortable: true, help: I18n.t("avo.competition_video.position_hint")
    field :title, as: :text
    # Long addresses are shortened in tables; both lists and the record page link straight to the video.
    field :url, as: :text, required: true, as_html: true,
                format_index_using: -> { link_to(truncate(value, length: 40), value, title: value, target: "_blank", rel: "noopener noreferrer") },
                format_show_using: -> { link_to(value, value, target: "_blank", rel: "noopener noreferrer") }
  end
end
