# atomic_admin
Engine to provide apis that power the atomic jolt admin app

# Usage

Add the gem to your project:
gem 'atomic_admin',  git: 'https://github.com/atomicjolt/atomic_admin.git', tag: '0.1.0'

Add the following to routes.rb:
  ```
  namespace :api do
    namespace :admin do
      mount AtomicAdmin::Engine => "/"
    end
  end
  ```

## Documentation

- [Interactions](docs/interactions.md): the settings pages an app adds to the admin app, and [grouping them](docs/interactions.md#groups) under headings in the settings nav.
- [Secrets](docs/secrets.md): keeping secrets out of the admin client, declaring your app's own, and marking them in forms.
- [Overriding Controllers](docs/overriding-controllers.md): customizing the gem's API controllers.
- [Background Jobs](docs/jobs.md): showing, retrying and deleting your app's queued jobs in the admin app, with the Que adapter or your own.
- [Deleting Application Instances](docs/deleting-application-instances.md)

## Admin JWKS

Requests from the admin app are signed with its key. Configure where the
public keys come from in an initializer:

  ```ruby
  AtomicAdmin.configure do |config|
    # Read the JWKS from this file in the config directory. config/k8s/ is
    # checked first (where External Secrets mounts it when deployed), then
    # config/, the same as ConfigLoader. It is read on every request, so
    # rotated keys are picked up without a restart. If it's set and neither
    # file exists, the app fails to start with
    # AtomicAdmin::JwtToken::MissingJwksError (except during assets:*
    # tasks, e.g. precompiling in a Docker build). Locally, save your admin
    # app's /jwks.json as config/admin-jwks.json.
    config.admin_jwks_file = "admin-jwks.json"

    # Or, without admin_jwks_file, fetch it from the admin app. Cached until a
    # token arrives with an unknown kid.
    # config.admin_jwks_url = "https://admin.example.com/jwks.json"
  end
  ```

## About

`GET /api/admin/v1/about` lists which versions the backend runs, for the
backend's About tab in the admin app. By default it shows atomic_admin Version,
Rails Version, Ruby Version and Environment. Add to it in an initializer:

  ```ruby
  AtomicAdmin.configure do |config|
    # Shown as "App Version", right after atomic_admin Version.
    config.app_version = "27.01.3"

    # Gets the list as a Hash of label => value and returns the Hash to show,
    # so it can add, change or remove entries. Blocks run in the order they
    # were added. Values are shown as strings; nil values are left out.
    config.about do |info|
      info.merge("Commit" => ENV["GIT_SHA"])
    end
  end
  ```
