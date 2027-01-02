const PDFDocument = require("pdfkit");

const MARGIN = 36;
const PADDING = 4;
const FONT_SIZE = 8;

// The built-in PDF fonts only cover Western European text
function printable(value) {
    return String(value ?? "").replace(/[^\n\x20-\x7e\xa0-\xff–—•…]/gu, "?");
}

// Columns are { label, width }, where width is relative to the other columns
function createPdf({ title, details, columns, rows }) {
    return new Promise((resolve, reject) => {
        const doc = new PDFDocument({ size: "A4", layout: "landscape", margin: MARGIN, info: { Title: title } });
        const chunks = [];
        doc.on("data", (chunk) => chunks.push(chunk));
        doc.on("end", () => resolve(Buffer.concat(chunks)));
        doc.on("error", reject);

        const totalWidth = columns.reduce((sum, { width }) => sum + width, 0);
        const widths = columns.map(({ width }) => (width / totalWidth) * (doc.page.width - 2 * MARGIN));
        const bottom = doc.page.height - MARGIN;
        let y = MARGIN;

        function drawRow(cells, { header = false } = {}) {
            doc.font(header ? "Helvetica-Bold" : "Helvetica").fontSize(FONT_SIZE);
            const texts = cells.map(printable);
            const height = Math.max(...texts.map((text, i) => doc.heightOfString(text || " ", { width: widths[i] - 2 * PADDING })))
                + 2 * PADDING;
            if (!header && y + height > bottom) {
                doc.addPage();
                y = MARGIN;
                drawRow(columns.map(({ label }) => label), { header: true });
                doc.font("Helvetica").fontSize(FONT_SIZE);
            }
            if (header) {
                doc.rect(MARGIN, y, doc.page.width - 2 * MARGIN, height).fill("#e2e8f0");
            }
            doc.fillColor("#0f172a");
            let x = MARGIN;
            texts.forEach((text, i) => {
                doc.text(text, x + PADDING, y + PADDING, { width: widths[i] - 2 * PADDING });
                x += widths[i];
            });
            y += height;
            doc.moveTo(MARGIN, y).lineTo(doc.page.width - MARGIN, y).lineWidth(0.5).stroke("#cbd5e1");
        }

        doc.font("Helvetica-Bold").fontSize(16).fillColor("#0f172a").text(printable(title), MARGIN, y);
        doc.font("Helvetica").fontSize(9).fillColor("#475569");
        details.forEach((line) => doc.text(printable(line)));
        y = doc.y + 10;
        drawRow(columns.map(({ label }) => label), { header: true });
        rows.forEach((row) => drawRow(row));
        doc.end();
    });
}

module.exports = { createPdf };
