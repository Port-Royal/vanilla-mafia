require Rails.root.join("lib/rack_attack_config")

RackAttackConfig.install!(Rails.application.config.middleware) if Rails.env.production?
