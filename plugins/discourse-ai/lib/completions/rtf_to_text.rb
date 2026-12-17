# frozen_string_literal: true

module DiscourseAi
  module Completions
    class RtfToText
<<<<<<< refs/backport/target
      MAX_INPUT_BYTES = 2 * 1024 * 1024
      MAX_EXTRACTED_TEXT_CHARS = 100_001
      MAX_GROUP_DEPTH = 100
      MAX_CONTROL_WORD_CHARS = 64

      GroupState = Struct.new(:skip, :uc, keyword_init: true)

      DESTINATION_CONTROL_WORDS = %w[
        annotation
        atnauthor
        atntime
        author
        buptim
        category
        colorschememapping
        colortbl
        comment
        company
        creatim
        datafield
        datastore
        doccomm
        docvar
        factoidname
        falt
        filetbl
        fldinst
        fonttbl
        footer
        footerf
        footerl
        footerr
        footnote
        formfield
        generator
        header
        headerf
        headerl
        headerr
        info
        keywords
        latentstyles
        listoverridetable
        listtable
        manager
        nextfile
        nonshppict
        object
        objdata
        operator
        pict
        pn
        pnseclvl
        private
        protusertbl
        revtbl
        rsidtbl
        shp
        shpgrp
        shpinst
        stylesheet
        subject
        template
        title
        txe
        userprops
        xmlnstbl
      ].freeze

      CONTROL_TEXT = {
        "bullet" => "•",
        "cell" => "\t",
        "column" => "\t",
        "emdash" => "—",
        "emspace" => " ",
        "endash" => "–",
        "enspace" => " ",
        "ldblquote" => "“",
        "line" => "\n",
        "lquote" => "‘",
        "page" => "\n",
        "par" => "\n",
        "qmspace" => " ",
        "rdblquote" => "”",
        "row" => "\n",
        "rquote" => "’",
        "sect" => "\n",
        "tab" => "\t",
      }.freeze

      ENCODING_BY_CODEPAGE = {
        437 => "IBM437",
        850 => "IBM850",
        852 => "IBM852",
        855 => "IBM855",
        857 => "IBM857",
        860 => "IBM860",
        861 => "IBM861",
        862 => "IBM862",
        863 => "IBM863",
        864 => "IBM864",
        865 => "IBM865",
        866 => "IBM866",
        869 => "IBM869",
        874 => "Windows-874",
        932 => "Windows-31J",
        936 => "GBK",
        949 => "Windows-949",
        950 => "Big5",
        1250 => "Windows-1250",
        1251 => "Windows-1251",
        1252 => "Windows-1252",
        1253 => "Windows-1253",
        1254 => "Windows-1254",
        1255 => "Windows-1255",
        1256 => "Windows-1256",
        1257 => "Windows-1257",
        1258 => "Windows-1258",
        65_001 => "UTF-8",
        20_127 => "US-ASCII",
        20_850 => "IBM850",
        28_591 => "ISO-8859-1",
      }.freeze

      class ParseLimitError < StandardError
      end

=======
>>>>>>> refs/backport/source
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("rtf", path)
      end

      def normalize_document_text(text)
        text
          .to_s
          .encode("UTF-8", invalid: :replace, undef: :replace, replace: "")
          .gsub("\u00A0", " ")
          .gsub(/\r\n?/, "\n")
          .gsub(/[ \t]+\n/, "\n")
          .gsub(/\n[ \t]+/, "\n")
          .gsub(/\n{3,}/, "\n\n")
          .strip
      end
    end
  end
end
