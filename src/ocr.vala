public class Gd.OCRModel : Object {
    public string code;
    public string name;
    public int64 size;
    public string? folder;
}

public class Gd.OCR : Object {
    private static OCR? instance;
    private static int tesseract_found = -1;

    public GenericArray<OCRModel> models { get; default = new GenericArray<OCRModel> (); }
    public string user_folder { get; private set; }
    private string system_folder;
    private Soup.Session? session;

    public static bool is_available () {
        if (tesseract_found < 0)
            tesseract_found = Environment.find_program_in_path ("tesseract") != null ? 1 : 0;
        return Config.OCR_ENABLED && tesseract_found == 1;
    }

    public static OCR get_default () {
        if (instance == null)
            instance = new OCR ();
        return instance;
    }

    construct {
        var data_dir = Environment.get_user_data_dir ();
        user_folder = FileUtils.test ("/.flatpak-info", FileTest.EXISTS) ? Path.build_filename (data_dir, "tessdata")
                                                                         : Path.build_filename (data_dir, "gradia", "tessdata");
        system_folder = find_system_folder ();
        load_models ();
    }

    private static string find_system_folder () {
        var prefix = Environment.get_variable ("TESSDATA_PREFIX");
        if (prefix != null && prefix != "")
            return prefix;
        var fallback = Path.build_filename (Config.OCR_DATADIR, "tessdata");
        foreach (var path in new string[] { fallback, "/usr/share/tesseract/tessdata", "/usr/share/tesseract-ocr/5/tessdata" })
            if (FileUtils.test (path, FileTest.IS_DIR))
                return path;
        return fallback;
    }

    private void load_models () {
        Json.Object data;
        try {
            var bytes = resources_lookup_data (Config.ROOT_PATH + "/models.json", ResourceLookupFlags.NONE);
            data = Json.from_string ((string) bytes.get_data ()).get_object ();
        } catch (Error e) {
            warning ("Could not read the OCR model list: %s", e.message);
            return;
        }
        var languages = Intl.get_language_names ();
        foreach (var code in data.get_members ()) {
            var entry = data.get_object_member (code);
            var name = entry.get_string_member_with_default ("english_name", code);
            var translations = entry.has_member ("translations") ? entry.get_object_member ("translations") : new Json.Object ();
            foreach (var language in languages) {
                if (translations.has_member (language)) {
                    name = translations.get_string_member (language);
                    break;
                }
            }
            models.add (new OCRModel () {
                code = code, name = name, size = entry.get_int_member_with_default ("size_bytes", 0), folder = folder_of (code)
            });
        }
        models.sort ((a, b) => strcmp (a.name, b.name));
    }

    private string? folder_of (string code) {
        foreach (var folder in new string[] { user_folder, system_folder })
            if (FileUtils.test (Path.build_filename (folder, code + ".traineddata"), FileTest.EXISTS))
                return folder;
        return null;
    }

    public OCRModel? find (string code) {
        foreach (var model in models)
            if (model.code == code)
                return model;
        return null;
    }

    public bool has_models () {
        return installed_models ().length > 0;
    }

    public GenericArray<OCRModel> installed_models () {
        var installed = new GenericArray<OCRModel> ();
        foreach (var model in models)
            if (model.folder != null)
                installed.add (model);
        return installed;
    }

    public async string recognize (Gdk.Texture image, OCRModel model) throws Error {
        var lang = model.code;
        if (model.code != "eng" && find ("eng")?.folder == model.folder)
            lang += "+eng";
        var process = new Subprocess.newv ({ "tesseract", "stdin", "stdout", "-l", lang, "--tessdata-dir", model.folder },
                                           SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
        Bytes output, errors;
        yield process.communicate_async (yield ImageIO.encode_async (image), null, out output, out errors);
        if (!process.get_successful ())
            throw new IOError.FAILED ("%s", text_of (errors));
        return text_of (output);
    }

    private static string text_of (Bytes? bytes) {
        if (bytes == null || bytes.get_size () == 0)
            return "";
        return ((string) bytes.get_data ()).substring (0, (long) bytes.get_size ()).strip ();
    }

    public async void download (OCRModel model) throws Error {
        if (session == null)
            session = new Soup.Session ();
        var message = new Soup.Message ("GET", "https://github.com/tesseract-ocr/tessdata_best/raw/4.1.0/%s.traineddata".printf (model.code));
        var bytes = yield session.send_and_read_async (message, Priority.DEFAULT, null);
        if (message.status_code != Soup.Status.OK)
            throw new IOError.FAILED ("HTTP error %u", message.status_code);
        DirUtils.create_with_parents (user_folder, 0755);
        yield File.new_build_filename (user_folder, model.code + ".traineddata").replace_contents_bytes_async (bytes, null, false, FileCreateFlags.NONE, null, null);
        model.folder = user_folder;
        Settings.get_default ().trained_data = model.code;
    }

    public void remove (OCRModel model) {
        FileUtils.unlink (Path.build_filename (user_folder, model.code + ".traineddata"));
        model.folder = folder_of (model.code);
    }
}
