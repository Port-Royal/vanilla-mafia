Rails.application.routes.draw do
  devise_for :users, controllers: { omniauth_callbacks: "users/omniauth_callbacks" }

  authenticate :user, ->(u) { u.can_manage_protocols? } do
    namespace :judge do
      resources :protocols, only: [ :index, :new, :create, :edit, :update ] do
        get :next_game_number, on: :collection
        member do
          patch :autosave
          get :live, to: "live_protocols#show"
          post "live/events", to: "live_protocol_events#create", as: :live_events
          delete "live/events/:action_id", to: "live_protocol_events#destroy", as: :live_event, constraints: { action_id: %r{[^/]+} }, format: false
          get "live/journal", to: "live_protocol_journals#show", as: :live_journal
          post "live/writer", to: "live_protocol_writers#create", as: :live_writer
          get :paper, to: "paper_protocols#show"
        end
      end

      resources :breakdowns, only: [ :index, :show, :new, :create, :edit, :update ] do
        scope module: :breakdowns do
          resources :seats, only: [ :update ]
          resources :phases, only: [ :create, :update, :destroy ]
          resources :speeches, only: [ :create, :update, :destroy ]
          resources :vote_rounds, only: [ :update, :destroy ]
          resources :moves, only: [ :create, :update, :destroy ]
        end
      end
    end
  end

  authenticate :user, ->(u) { u.can_manage_news? } do
    namespace :admin do
      resources :news, only: [ :index, :new, :create, :show, :edit, :update, :destroy ] do
        member do
          patch :publish
          patch :unpublish
        end
      end
    end
  end

  authenticate :user, ->(u) { u.admin? } do
    namespace :admin do
      resource :telegram_settings, only: [ :show ], path: "telegram"
      resources :telegram_authors, only: [ :create, :update, :destroy ], path: "telegram/authors"
      resource :broadcast_settings, only: [ :show, :update ], path: "broadcast"
    end
  end

  authenticate :user, ->(u) { u.admin? } do
    mount Avo::Engine => "/avo"
  end

  root to: "home#index"

  resources :competitions, only: [ :show ], param: :slug

  get "seasons/:number", to: "legacy_redirects#season", as: :season
  get "seasons/:season_number/series/:number", to: "legacy_redirects#series", as: :season_series

  resources :news, only: [ :index, :show ], param: :slug
  resources :games, only: [ :show ], param: :slug do
    member do
      get :overlay
    end
  end
  get "overlay", to: "table_overlays#show", as: :overlay
  get "overlay/tables/:number", to: "table_overlays#show", as: :table_overlay, constraints: { number: /[1-9]\d*/ }
  # Broadcast scenes for OBS, public like the overlays: table 1's scenes at the top, every table's under /tables/N.
  # A scene is the <scene>.html page of the broadcast style; the files it loads sit under the style's folder.
  constraints(number: /[1-9]\d*/) do
    get "broadcast/tables/:number/state.json", to: "broadcast_states#show", as: :broadcast_state, format: false
    get "broadcast/tables/:number/styles/:style/files/:name", to: "broadcast_files#show", as: :broadcast_file,
                                                             constraints: { style: /[a-z0-9-]+/, name: %r{[^/]+} }, format: false
    get "broadcast/tables/:number/:scene", to: "broadcast_scenes#show", as: :broadcast_table_scene,
                                           constraints: { scene: /[a-z0-9][a-z0-9_-]*/ }, format: false
  end
  get "broadcast/:scene", to: "broadcast_scenes#show", as: :broadcast_scene, constraints: { scene: /[a-z0-9][a-z0-9_-]*/ }, format: false
  resources :players, only: [ :show ], param: :slug do
    resource :claim, only: [ :create ], controller: "player_claims"
    resource :dispute, only: [ :new, :create ], controller: "player_disputes"
  end
  resource :locale, only: [ :update ]
  resource :datetime_format, only: [ :update ]
  resource :profile, only: [ :edit, :update ] do
    resources :api_tokens, only: [ :create, :destroy ]
    namespace :music do
      # The callback path is registered with Google as the OAuth redirect URI: keep it at /profile/music/youtube/callback.
      resource :youtube, only: [ :create, :destroy ], controller: "youtube" do
        get :callback
        resource :playlist, only: [ :update ], controller: "youtube_playlists"
      end
    end
  end
  resource :notification_settings, only: [ :edit, :update ]
  resources :announcement_dismissals, only: [ :create ], path: "announcements/dismiss"

  namespace :podcast do
    resource :feed, only: [ :show ], controller: "feed"
    resources :episodes, only: [ :index, :show ] do
      resource :position, only: [ :update ], controller: "playback_positions"
      resource :audio, only: [ :show ], controller: "audio"
    end
    resources :playlists, only: [ :index, :show ]
  end

  get "help", to: "help#index", as: :help_index
  get "help/:slug", to: "help#show", as: :help

  get "hall", to: "hall_of_fame#show"
  get "stats", to: "stats#show"
  resources :documents, only: [ :index, :show ], param: :slug

  # The exceptions app answers an error under /api/ in the API's envelope; a request to "/404" itself is a page.
  constraints ->(request) { request.original_fullpath.start_with?("/api/") } do
    match "/:code", to: "api/errors#show", via: :all, constraints: { code: /[45]\d\d/ }
  end

  match "/404", to: "errors#show", via: :all, defaults: { code: 404 }
  match "/422", to: "errors#show", via: :all, defaults: { code: 422 }
  match "/500", to: "errors#show", via: :all, defaults: { code: 500 }

  namespace :api do
    namespace :v1 do
      get "me", to: "me#show"
      resources :games, only: [ :index, :show ], param: :slug do
        member do
          get :events, to: "game_events#index"
          post :events, to: "game_events#create"
          delete "actions/:action_id", to: "game_actions#destroy", as: :action, constraints: { action_id: %r{[^/]+} }, format: false
          post :writer, to: "game_writers#create"
          delete :writer, to: "game_writers#destroy"
          put :host_state, to: "game_host_states#update"
        end
      end
      namespace :music do
        get "playlists", to: "playlists#index"
        get "changes", to: "changes#index"
        put "inventory", to: "inventories#update"
        post "removals", to: "removals#create"
        get "removals/:client_id", to: "removals#show", as: :removal, constraints: { client_id: %r{[^/]+} }, format: false
        put "device", to: "devices#update"
        delete "device", to: "devices#destroy"
      end
    end
  end

  namespace :webhooks do
    post "telegram", to: "telegram#create", as: :telegram
  end

  post "csp_violation_reports", to: "csp_violation_reports#create", as: :csp_violation_reports

  get "up" => "rails/health#show", as: :rails_health_check
end
