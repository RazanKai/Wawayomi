local DocumentRegistry = require("document/documentregistry")
local PdfDocument = require("document/pdfdocument")

local CbzDocument = PdfDocument:extend{}

function CbzDocument:register(registry)
    registry:addProvider("cbz", "application/vnd.comicbook+zip", self, 110)
    registry:addProvider("cbz", "application/x-cbz", self, 110)
end

local cbz = CbzDocument:extend{}
cbz:register(DocumentRegistry)
return cbz
