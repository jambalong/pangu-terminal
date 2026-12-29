require "open3"
require "tempfile"

module GameData
  # Fills image files that are still missing after images:download and
  # forte:download_skill_icons, using the game client icons from encore.moe and
  # then the mirror in config/game_data_sources.yml. Never overwrites.
  class ImageFallback < ApplicationService
    def initialize(client: EncoreClient.new, http: Http.new, root: Rails.public_path, dry_run: false,
      mirror: EncoreClient.config["icon_mirror"])
      @client = client
      @http = http
      @root = Pathname(root)
      @dry_run = dry_run
      @mirror = mirror
    end

    # Returns { saved: [path], failed: [[path, reason]] }.
    def call
      jobs.each_with_object({ saved: [], failed: [] }) do |(path, url, size), result|
        next if file(path).exist?
        next result[:failed] << [ path, "no icon in the game data" ] if url.blank?

        convert(*download(url), file(path), size) unless @dry_run
        result[:saved] << path
      rescue Http::Error, RuntimeError => e
        result[:failed] << [ path, e.message ]
      end
    end

    private

    def file(path) = @root.join(path.delete_prefix("/"))

    def jobs
      resonators = @client.resonators.index_by(&:name)
      weapons = @client.weapons.index_by(&:name)
      items = @client.items.index_by(&:name)

      Resonator.order(:name).flat_map { |r| resonator_jobs(r, resonators[r.name]) } +
        Weapon.order(:name).map { |w| [ w.image_url, weapons[w.name]&.icon, 256 ] } +
        Material.order(:name).map { |m| [ m.image_url, items[m.name]&.icon, 256 ] }
    end

    def resonator_jobs(local, remote)
      icons = (local.forte_icons["skill_icons"] || {}).map { |key, path| [ path, remote&.skill_icons&.dig(key), 64 ] }
      [ [ local.image_url, remote&.icon, 256 ] ] + icons
    end

    # Returns the image bytes and their file extension.
    def download(url)
      [ @http.get(url), File.extname(url) ]
    rescue Http::Error
      tail = url[%r{/Common/Image/(.+)\.\w+\z}, 1]
      raise unless @mirror && tail

      [ @http.get("#{@mirror}/#{tail}.avif"), ".avif" ]
    end

    def convert(body, extension, dest, size)
      box = "#{size}x#{size}"
      FileUtils.mkdir_p(dest.dirname)
      Tempfile.create([ "icon", extension ], binmode: true) do |source|
        source.write(body)
        source.flush
        _out, error, status = Open3.capture3(magick, source.path, "-background", "none", "-resize", box, "-gravity", "center",
          "-extent", box, "#{dest.extname.delete('.')}:#{dest}")
        raise "ImageMagick failed: #{error.strip}" unless status.success?
      end
    end

    def magick
      @magick ||= %w[magick convert].find { |bin| system("which #{bin} > /dev/null 2>&1") } || raise("ImageMagick is required")
    end
  end
end
