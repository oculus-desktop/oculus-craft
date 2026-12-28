[CCode (cheader_filename = "craft-thesaurus.h")]
namespace CraftThesaurus {
    [Compact, CCode (cname = "OcThesaurus", free_function = "oc_thesaurus_free", cprefix = "oc_thesaurus_")]
    public class Handle {
        [CCode (cname = "oc_thesaurus_open")]
        public Handle (string idx_path, string dat_path);
        public string? lookup (string word);
    }
}
