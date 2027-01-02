const RETENTION_DAYS = 30;
const RETENTION_MS = RETENTION_DAYS * 24 * 60 * 60 * 1000;

function httpError(statusCode, message) {
    return Object.assign(new Error(message), { statusCode });
}

async function deleteGridFsSafely(gridFsBucket, gridFsId) {
    if (!gridFsBucket || !gridFsId) {
        return;
    }
    try {
        await gridFsBucket.delete(gridFsId);
    } catch (error) {
        if (!/File ?Not ?Found/i.test(error?.message || "")) {
            throw error;
        }
    }
}

function createDeletedItems({ DeletedItem, FlightLog, FlightPlan, gridFsBucket }) {
    const models = { log: FlightLog, mission: FlightPlan };

    // The copy is stored first, so that an interruption can never lose a record
    async function moveToBin(kind, documents, actor) {
        if (documents.length === 0) {
            return 0;
        }
        if (!DeletedItem) {
            throw httpError(503, "The deleted items bin is unavailable; nothing was deleted.");
        }
        for (const document of documents) {
            await DeletedItem.create({
                kind,
                owner: document.owner,
                name: (kind === "log" ? document.originalName : document.name) || "",
                size: document.size ?? null,
                gridFsId: document.gridFsId ?? null,
                deletedBy: actor.username,
                deletedAt: new Date(),
                document,
            });
        }
        await models[kind].deleteMany({ _id: { $in: documents.map((document) => document._id) } });
        return documents.length;
    }

    async function findDeletedLogs(owner, fields = {}) {
        return DeletedItem ? DeletedItem.find({ kind: "log", owner, ...fields }).select("name size").lean() : [];
    }

    async function getItem(id) {
        const item = DeletedItem ? await DeletedItem.findById(id) : null;
        if (!item) {
            throw httpError(404, "Deleted item not found.");
        }
        return item;
    }

    async function restore(id) {
        const item = await getItem(id);
        const Model = models[item.kind];
        try {
            // Written directly so that the record keeps its original dates
            await Model.collection.insertOne(item.document);
        } catch (error) {
            if (error?.code !== 11000) {
                throw error;
            }
            if (await Model.countDocuments({ _id: item.document._id }) === 0) {
                throw httpError(409, `${item.name} is already in this account because it was uploaded again.`);
            }
        }
        await DeletedItem.deleteOne({ _id: item._id });
        return item;
    }

    async function purge(item) {
        if (item.gridFsId && await FlightLog.countDocuments({ gridFsId: item.gridFsId }) === 0) {
            await deleteGridFsSafely(gridFsBucket, item.gridFsId);
        }
        await DeletedItem.deleteOne({ _id: item._id });
    }

    async function purgeOne(id) {
        const item = await getItem(id);
        await purge(item);
        return item;
    }

    async function purgeMatching(filter) {
        const items = DeletedItem ? await DeletedItem.find(filter).select("gridFsId").lean() : [];
        for (const item of items) {
            await purge(item);
        }
        return items.length;
    }

    return {
        moveToBin,
        findDeletedLogs,
        restore,
        purgeOne,
        purgeExpired: () => purgeMatching({ deletedAt: { $lt: new Date(Date.now() - RETENTION_MS) } }),
        purgeOwner: (owner) => purgeMatching({ owner }),
    };
}

module.exports = { RETENTION_DAYS, RETENTION_MS, createDeletedItems, deleteGridFsSafely };
