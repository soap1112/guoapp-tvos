package app.duanju.tv.core

import kotlinx.serialization.json.JsonObject

data class BrowseCategory(
    val id: String,
    val name: String,
)

data class BrowseCatalogPage(
    val items: List<SeriesItem>,
    val page: Int,
    val hasMore: Boolean,
    val warning: String,
)

object CoreBrowseClient {
    suspend fun fetchCategories(source: String = "hongguo"): List<BrowseCategory> {
        val data = CoreClient.call(mapOf("action" to "categories", "source" to source, "force" to false))
        return data.objects("items").map { BrowseCategory(it.string("id"), it.string("name").ifEmpty { "全部" }) }
    }

    suspend fun fetchCatalog(
        source: String = "hongguo",
        page: Int = 1,
        category: String = "",
        force: Boolean = false,
    ): BrowseCatalogPage {
        val data =
            CoreClient.call(
                mapOf("action" to "catalog", "source" to source, "page" to page, "query" to "", "category" to category, "force" to force),
            )
        return BrowseCatalogPage(
            items = data.objects("items").map(SeriesItem::fromJson),
            page = data.int("page").takeIf { it > 0 } ?: page,
            hasMore = data.boolean("hasMore"),
            warning = data.string("warning"),
        )
    }
}
