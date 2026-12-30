// See LEMWordsController.h.

#import "LEMWordsController.h"

#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPlus.h"
#import "LEMWords.h"

@implementation LEMWordsController {
    NSMutableArray<NSString *> *_words;
}

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped]))
        _words = [LEMWordsFromText([FBPPrefs.shared stringForKey:FBPKeyLemHiddenWords]) mutableCopy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.lemwords.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"word"];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addTapped)];
}

- (void)keep {
    [FBPPrefs.shared setString:[_words componentsJoinedByString:@"\n"] forKey:FBPKeyLemHiddenWords];
    [FBPPrefs.shared commit];
}

- (void)addTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:FBPL(@"words.add")
                                                                   message:FBPL(@"words.add.message")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = FBPL(@"words.add.placeholder");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.save") style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *typed = [weakAlert.textFields.firstObject.text stringByReplacingOccurrencesOfString:@"," withString:@"\n"];
        NSString *all = [[self->_words componentsJoinedByString:@"\n"] stringByAppendingFormat:@"\n%@", typed ?: @""];
        self->_words = [LEMWordsFromText(all) mutableCopy];
        [self keep];
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_words.count + 1;
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return FBPL(@"words.footer"); }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"word" forIndexPath:path];
    BOOL add = path.row == (NSInteger)_words.count;
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.text = add ? FBPL(@"words.add") : _words[(NSUInteger)path.row];
    cell.textLabel.font = FBPFont(17, UIFontWeightRegular);
    cell.textLabel.textColor = add ? FBPTintColor() : UIColor.labelColor;
    cell.textLabel.numberOfLines = 0;
    cell.selectionStyle = add ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.row == (NSInteger)_words.count) [self addTapped];
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return path.row < (NSInteger)_words.count;
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || path.row >= (NSInteger)_words.count) return;
    [_words removeObjectAtIndex:(NSUInteger)path.row];
    [self keep];
    [table deleteRowsAtIndexPaths:@[ path ] withRowAnimation:UITableViewRowAnimationAutomatic];
}

@end
