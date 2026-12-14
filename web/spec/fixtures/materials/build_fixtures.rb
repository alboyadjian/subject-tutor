# frozen_string_literal: true

require 'base64'
require 'fileutils'
require 'pdf-reader'
require 'zip'

module SyntheticPdfBuilder
  class << self
    def build(path, lines)
      text_ops = lines.each_with_index.map do |line, idx|
        escaped = line.gsub('\\', '\\\\').gsub('(', '\\(').gsub(')', '\\)')
        "BT /F1 12 Tf 50 #{740 - (idx * 24)} Td (#{escaped}) Tj ET"
      end.join("\n")

      File.binwrite(path, assemble_pdf(pdf_objects(text_ops)))
    end

    def clean_maths_lines
      [
        'Year 7 Fractions Practice Worksheet',
        '1. Calculate 2/3 + 1/6 [2 marks]',
        '2. Calculate 2 1/4 - 3/4 [2 marks]',
        '3. Calculate 3/5 x 10/9 [2 marks]',
        '4. Calculate 5/6 / 2/3 [2 marks]',
        '5. Word problem: A baker uses 1 1/2 cups of flour per loaf for 3 loaves.',
        '   How many cups in total? [3 marks]'
      ]
    end

    def corrupted_maths_lines
      ["\x01\x02 / \x03\x04", '// ?? \x07\x08', "1. \x01/\x02 + \x03/\x04"]
    end

    private def pdf_objects(stream_body)
      [
        '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj',
        '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj',
        '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] ' \
        '/Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >> endobj',
        '4 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj',
        "5 0 obj << /Length #{stream_body.bytesize} >> stream\n#{stream_body}\nendstream endobj"
      ]
    end

    private def assemble_pdf(objects)
      out = +"%PDF-1.4\n"
      offsets = [0]
      objects.each do |obj|
        offsets << out.bytesize
        out << "#{obj}\n"
      end
      xref_pos = out.bytesize
      out << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n"
      offsets[1..].each { |off| out << format("%010d 00000 n \n", off) }
      out << "trailer << /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref_pos}\n%%EOF\n"
    end
  end
end

module SyntheticFixtures
  DIR = __dir__
  TINY_PNG = Base64.decode64(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a8b8AAAAASUVORK5CYII='
  )

  class << self
    def build_all!
      build_pptx(File.join(DIR, 'humanities_slide_deck.pptx'))
      SyntheticPdfBuilder.build(File.join(DIR, 'maths_worksheet_clean.pdf'),
                                SyntheticPdfBuilder.clean_maths_lines)
      SyntheticPdfBuilder.build(File.join(DIR, 'maths_worksheet_corrupted.pdf'),
                                SyntheticPdfBuilder.corrupted_maths_lines)
    end

    def build_pptx(path)
      FileUtils.rm_f(path)
      Zip::File.open(path, create: true) do |zip|
        write_pptx_metadata(zip)
        write_pptx_slides(zip)
        zip.get_output_stream('ppt/media/image1.png') { |io| io.write(TINY_PNG) }
      end
    end

    def write_pptx_metadata(zip)
      zip.get_output_stream('[Content_Types].xml') { |io| io.write(content_types_xml) }
      zip.get_output_stream('_rels/.rels') { |io| io.write(root_rels_xml) }
      zip.get_output_stream('ppt/presentation.xml') { |io| io.write(presentation_xml) }
    end

    def write_pptx_slides(zip)
      slides_data.each_with_index do |lines, idx|
        zip.get_output_stream("ppt/slides/slide#{idx + 1}.xml") { |io| io.write(slide_xml(lines)) }
      end
      zip.get_output_stream('ppt/slides/_rels/slide2.xml.rels') { |io| io.write(slide2_rels_xml) }
      zip.get_output_stream('ppt/notesSlides/notesSlide2.xml') { |io| io.write(notes_slide2_xml) }
    end

    def slides_data
      [
        ['The Riverlands Canal System', 'Key developments from 1620 to 1680.'],
        ['Lock Gates & Toll Stations Diagram',
         'The Grand Canal Charter was signed in 1648.',
         'Double-locks raised barges across the ridge.'],
        ["Primary Source: Harbourmaster's Ledger (1655)",
         'Entry: 14 barges carrying 80 sacks of grain paid 4 silver marks each.',
         'Question: What can you infer about grain trade volume in 1655?'],
        ['Thank you for reviewing!', 'Licensed under CC BY-NC 4.0']
      ]
    end

    def content_types_xml
      <<~XML
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Default Extension="png" ContentType="image/png"/>
        </Types>
      XML
    end

    def root_rels_xml
      <<~XML
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
        </Relationships>
      XML
    end

    def presentation_xml
      <<~XML
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"/>
      XML
    end

    def slide2_rels_xml
      <<~XML
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image1.png"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide2.xml"/>
        </Relationships>
      XML
    end

    def notes_slide2_xml
      slide_xml(['Speaker note: Compare lock gate height with the 1642 charter map.'])
    end

    def slide_xml(lines)
      paragraphs = lines.map do |line|
        escaped = line.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;')
        "<a:p><a:r><a:t>#{escaped}</a:t></a:r></a:p>"
      end.join
      <<~XML
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
          <p:cSld><p:spTree><p:sp><p:txBody>#{paragraphs}</p:txBody></p:sp></p:spTree></p:cSld>
        </p:sld>
      XML
    end
  end
end

SyntheticFixtures.build_all! if $PROGRAM_NAME == __FILE__
