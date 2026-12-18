source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

# Specify your gem"s dependencies in atomic_admin.gemspec.
gemspec

# Dev dependencies

gem "sqlite3"

gem "sprockets-rails"

# Start debugger with binding.b [https://github.com/ruby/debug]
# gem "debug", ">= 1.0.0"



# The Que job adapter's tests (test/lib/jobs/que_adapter_test.rb) require these
# themselves and only run when QUE_TEST_DATABASE_URL is set.
group :development, :test do
  gem "pg", require: false
  gem "que", "~> 2.2", require: false
end
