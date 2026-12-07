import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:breakfast_buddy/core/constants/app_colors.dart';
import 'package:breakfast_buddy/core/services/product_service.dart';
import 'package:breakfast_buddy/models/product_model.dart';
import 'package:breakfast_buddy/providers/cart_provider.dart';
import 'package:breakfast_buddy/widgets/loading_widget.dart';
import 'package:breakfast_buddy/widgets/product_card.dart';

import 'product_details_screen.dart';

// Full screen search across all available products.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ProductService _productService = const ProductService();
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addProductToCart(ProductModel product) async {
    try {
      await context.read<CartProvider>().addToCart(product);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${product.name} added to cart'),
          duration: const Duration(milliseconds: 800),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
              child: Text(
                'Search',
                style: GoogleFonts.outfit(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryBrown,
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
              child: TextField(
                controller: _searchController,
                autofocus: false,
                onChanged: (value) {
                  setState(() {
                    _searchQuery = value.trim();
                  });
                },
                decoration: InputDecoration(
                  hintText: 'Search croissants, coffee, pancakes...',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.mutedText,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: AppColors.mutedText,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _searchQuery = '';
                            });
                          },
                          icon: const Icon(
                            Icons.close,
                            color: AppColors.primaryBrown,
                          ),
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppColors.inputBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppColors.inputBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppColors.orange),
                  ),
                ),
              ),
            ),

            Expanded(
              child: StreamBuilder<List<ProductModel>>(
                stream: _productService.getAllAvailableProducts(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LoadingWidget(message: 'Loading products...');
                  }

                  if (snapshot.hasError) {
                    return const Center(
                      child: Text(
                        'Something went wrong while loading products.',
                        style: TextStyle(color: AppColors.secondaryText),
                      ),
                    );
                  }

                  final allProducts = snapshot.data ?? [];

                  final results = _searchQuery.isEmpty
                      ? allProducts
                      : allProducts.where((product) {
                          final query = _searchQuery.toLowerCase();

                          return product.name.toLowerCase().contains(query) ||
                              product.description.toLowerCase().contains(
                                query,
                              ) ||
                              product.subCategory.toLowerCase().contains(query);
                        }).toList();

                  if (results.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(30),
                        child: Text(
                          'No products found. Try another name.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ),
                    );
                  }

                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    itemCount: results.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 16,
                          childAspectRatio: 0.67,
                        ),
                    itemBuilder: (context, index) {
                      final product = results[index];

                      return GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ProductDetailsScreen(product: product),
                            ),
                          );
                        },
                        child: ProductCard(
                          product: product,
                          onAddToCart: () {
                            _addProductToCart(product);
                          },
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
