# Run using bin/ci. Mirrors .github/workflows/ci.yml, one step per workflow command; spec/config/ci_spec.rb keeps
# the two in sync. Runner setup (apt-get libvips) is left to the local machine, the SARIF upload to GitHub.
# The audits need the network: bundler-audit and npm audit fetch their advisory databases.

CI.run do
  step "Style: Ruby", "bin/rubocop"
  step "Seeds: FeatureToggle keys", "bin/rails seeds:validate"

  step "Security: Brakeman code analysis", "bin/brakeman --no-pager"
  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"

  step "JS: Install development dependencies", "npm ci --ignore-scripts"
  step "JS: Dependency audit", "npm audit --audit-level=high"
  step "JS: Tests", "npm test"

  step "Tests: Prepare database", "env RAILS_ENV=test bin/rails db:test:prepare"
  step "Tests: RSpec", %(env RAILS_ENV=test bundle exec rspec --exclude-pattern "spec/system/**/*_spec.rb")
  step "Tests: Build Tailwind CSS", "env RAILS_ENV=test bin/rails tailwindcss:build"
  step "Tests: System", "env RAILS_ENV=test NO_COVERAGE=1 bundle exec rspec spec/system"
end
