const { strToU8, zipSync } = require("fflate");

const XML_HEADER = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const OFFICE = "http://schemas.openxmlformats.org/officeDocument/2006";
const PACKAGE = "http://schemas.openxmlformats.org/package/2006";
const MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
const MAX_CELL_LENGTH = 32767;

function escapeXml(value) {
    return String(value)
        .slice(0, MAX_CELL_LENGTH)
        // Control characters are not allowed in XML
        .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]/g, "")
        .replace(/[&<>"]/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[char]);
}

function cellXml(value, bold = false) {
    if (typeof value === "number" && Number.isFinite(value)) {
        return `<c><v>${value}</v></c>`;
    }
    // Text cells are never run as formulas
    return `<c t="inlineStr"${bold ? ' s="1"' : ""}><is><t xml:space="preserve">${escapeXml(value ?? "")}</t></is></c>`;
}

// An .xlsx file with one sheet. Columns are { label, width } and rows are arrays of text or numbers.
function createSpreadsheet({ sheetName, columns, rows }) {
    const rowXml = (cells, bold) => `<row>${cells.map((cell) => cellXml(cell, bold)).join("")}</row>`;
    const files = {
        "[Content_Types].xml": `${XML_HEADER}<Types xmlns="${PACKAGE}/content-types">`
            + '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            + '<Default Extension="xml" ContentType="application/xml"/>'
            + '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
            + '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
            + '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
            + "</Types>",
        "_rels/.rels": `${XML_HEADER}<Relationships xmlns="${PACKAGE}/relationships">`
            + `<Relationship Id="rId1" Type="${OFFICE}/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
        "xl/workbook.xml": `${XML_HEADER}<workbook xmlns="${MAIN}" xmlns:r="${OFFICE}/relationships">`
            + `<sheets><sheet name="${escapeXml(sheetName)}" sheetId="1" r:id="rId1"/></sheets></workbook>`,
        "xl/_rels/workbook.xml.rels": `${XML_HEADER}<Relationships xmlns="${PACKAGE}/relationships">`
            + `<Relationship Id="rId1" Type="${OFFICE}/relationships/worksheet" Target="worksheets/sheet1.xml"/>`
            + `<Relationship Id="rId2" Type="${OFFICE}/relationships/styles" Target="styles.xml"/></Relationships>`,
        "xl/styles.xml": `${XML_HEADER}<styleSheet xmlns="${MAIN}">`
            + '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
            + '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
            + "<borders count=\"1\"><border/></borders>"
            + '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
            + '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
            + '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>',
        "xl/worksheets/sheet1.xml": `${XML_HEADER}<worksheet xmlns="${MAIN}">`
            + '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
            + `<cols>${columns.map(({ width }, i) => `<col min="${i + 1}" max="${i + 1}" width="${width}" customWidth="1"/>`).join("")}</cols>`
            + `<sheetData>${rowXml(columns.map(({ label }) => label), true)}${rows.map((row) => rowXml(row)).join("")}</sheetData></worksheet>`,
    };
    return Buffer.from(zipSync(Object.fromEntries(Object.entries(files).map(([name, xml]) => [name, strToU8(xml)]))));
}

module.exports = { createSpreadsheet };
