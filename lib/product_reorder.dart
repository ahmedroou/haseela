import 'package:flutter/material.dart';
import 'design.dart';
import 'domain.dart';
import 'forms.dart';
import 'store.dart';

class ProductReorderPage extends StatefulWidget {
  const ProductReorderPage({super.key, required this.store});

  final AppStore store;

  @override
  State<ProductReorderPage> createState() => _ProductReorderPageState();
}

class _ProductReorderPageState extends State<ProductReorderPage> {
  late bool automatic = widget.store.automaticProductOrder;
  late Future<List<Product>> automaticProducts = load(automaticOrder: true);
  late Future<List<Product>> manualProducts = load(automaticOrder: false);
  bool changed = false, saving = false;
  String? error;

  Future<List<Product>> load({required bool automaticOrder}) async {
    final items = await widget.store.database.products(
      limit: null,
      automaticOrder: automaticOrder,
    );
    if (!automaticOrder && items.every((p) => p.sortOrder == 0)) {
      return widget.store.database.products(limit: null, automaticOrder: true);
    }
    return items;
  }

  void move(List<Product> items, int from, int to) {
    if (saving || from == to) return;
    setState(() {
      items.insert(to, items.removeAt(from));
      changed = true;
      error = null;
    });
  }

  Future<void> save(List<Product> items) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.store.mutate(
        () => automatic
            ? widget.store.database.useAutomaticProductOrder()
            : widget.store.database.saveProductOrder(
                items.map((p) => p.id).toList(),
              ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('ترتيب المنتجات')),
      body: SafeArea(
        child: FutureBuilder<List<Product>>(
          key: ValueKey(automatic),
          future: automatic ? automaticProducts : manualProducts,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: TextButton(
                  onPressed: () {
                    setState(() {
                      if (automatic) {
                        automaticProducts = load(automaticOrder: true);
                      } else {
                        manualProducts = load(automaticOrder: false);
                      }
                    });
                  },
                  child: const Text('إعادة تحميل المنتجات'),
                ),
              );
            }
            final items = snapshot.data;
            if (items == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (items.isEmpty) {
              return const Center(child: Text('لا توجد منتجات لترتيبها'));
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final mode in [true, false])
                            ChoiceChip(
                              key: ValueKey(
                                'product_order_${mode ? 'auto' : 'manual'}',
                              ),
                              label: Text(mode ? 'الأكثر طلبًا' : 'يدوي'),
                              selected: automatic == mode,
                              onSelected: saving || automatic == mode
                                  ? null
                                  : (_) => setState(() {
                                      automatic = mode;
                                      error = null;
                                    }),
                            ),
                        ],
                      ),
                      if (automatic)
                        Text(
                          'حسب مجموع الكميات في آخر ١٠ حسابات.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: items.length,
                    onReorder: (from, to) =>
                        move(items, from, to > from ? to - 1 : to),
                    itemBuilder: (context, index) {
                      final product = items[index];
                      return ListTile(
                        key: ValueKey(product.id),
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 5,
                        ),
                        title: Text(product.name),
                        subtitle: MoneyLine(
                          product.sale,
                          size: 13,
                          animated: false,
                        ),
                        trailing: automatic
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: ValueKey(
                                      'move_product_to_top_${product.id}',
                                    ),
                                    tooltip: 'نقل إلى أعلى القائمة',
                                    onPressed: index == 0 || saving
                                        ? null
                                        : () => move(items, index, 0),
                                    icon: const Icon(
                                      Icons.vertical_align_top_rounded,
                                      size: 19,
                                    ),
                                  ),
                                  ReorderableDragStartListener(
                                    index: index,
                                    enabled: !saving,
                                    child: const SizedBox(
                                      width: 42,
                                      height: 48,
                                      child: Tooltip(
                                        message: 'اسحبي لتغيير الترتيب',
                                        child: Icon(Icons.drag_handle_rounded),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null) FormErrorText(error!),
                      FilledButton(
                        key: const ValueKey('save_product_order'),
                        onPressed:
                            !saving &&
                                (automatic !=
                                        widget.store.automaticProductOrder ||
                                    (!automatic && changed))
                            ? () => save(items)
                            : null,
                        child: Text(saving ? 'جارٍ الحفظ…' : 'حفظ الترتيب'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
