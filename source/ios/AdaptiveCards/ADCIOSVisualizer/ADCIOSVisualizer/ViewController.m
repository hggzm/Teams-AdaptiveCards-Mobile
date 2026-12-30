//
//  ViewController.m
//  ViewController
//
//  Copyright © 2020 Microsoft. All rights reserved.
//

#import "ViewController.h"
#import "ACRChatWindow.h"
#import "ACRCustomSubmitTargetBuilder.h"
#import "ADCResolver.h"
#import "AdaptiveCards/ACRButton.h"
#import "AdaptiveFileBrowserSource.h"
#import "CustomActionNewType.h"
#import "CustomActionOpenURLRenderer.h"
#import "CustomActionSetRenderer.h"
#import "CustomInputNumberRenderer.h"
#import "CustomProgressBarRenderer.h"
#import "CustomTextBlockRenderer.h"
#import <SafariServices/SafariServices.h>
#import "ACRCustomFeatureFlagResolver.h"
#import "ACRCustomImageResolver.h"

// the width of the AdaptiveCards does not need to be set.
// if the width for Adaptive Cards is zero, the width is determined by the contraint(s) set externally on the card.
CGFloat kAdaptiveCardsWidth = 0;
CGFloat kFileBrowserWidth = 0;

@interface ViewController () {
    id<ACRIBaseActionSetRenderer> _defaultRenderer;
    ACRChatWindow *_dataSource;
    __weak UIView *_targetView;
    dispatch_queue_t _global_queue;
    __weak AVPlayerViewController *_mediaViewController;
}

@end

@implementation ViewController

UIColor* defaultButtonBackgroundColor;

+ (void)applyConstraints:(NSArray<NSString *> *)formats variables:(NSDictionary *)variables
{
    NSArray<NSLayoutConstraint *> *constraints = nil;

    for (NSString *format in formats) {
        constraints = [NSLayoutConstraint constraintsWithVisualFormat:format
                                                              options:0
                                                              metrics:nil
                                                                views:variables];
        [NSLayoutConstraint activateConstraints:constraints];
    }
}

- (IBAction)toggleCustomRenderer:(UISwitch *)sender
{
    [self.view endEditing:YES];
    ACRRegistration *registration = [ACRRegistration getInstance];

    if (_enableCustomRendererSwitch.isOn) {
        // enum will be part of API in next iterations when custom renderer extended to non-action
        // type - tracked by issue #809
        [registration setActionRenderer:[CustomActionOpenURLRenderer getInstance]
                      actionElementType:ACROpenUrl
                    useResourceResolver:YES];
        [registration setBaseCardElementRenderer:[CustomTextBlockRenderer getInstance]
                                 cardElementType:ACRTextBlock
                             useResourceResolver:YES];
        [registration setBaseCardElementRenderer:[CustomInputNumberRenderer getInstance]
                                 cardElementType:ACRNumberInput
                             useResourceResolver:YES];
        [registration setBaseCardElementRenderer:[CustomActionSetRenderer getInstance] cardElementType:ACRActionSet useResourceResolver:YES];

        [[ACRTargetBuilderRegistration getInstance] setTargetBuilder:[ACRCustomSubmitTargetBuilder getInstance] actionElementType:ACRSubmit capability:ACRAction];
        [[ACRTargetBuilderRegistration getInstance] setTargetBuilder:[ACRCustomSubmitTargetBuilder getInstance] actionElementType:ACRSubmit capability:ACRQuickReply];
        _defaultRenderer = [registration getActionSetRenderer];
        [registration setActionSetRenderer:self];
    } else {
        [registration setActionRenderer:nil actionElementType:ACROpenUrl];
        [registration setBaseCardElementRenderer:nil cardElementType:ACRTextBlock];
        [registration setBaseCardElementRenderer:nil cardElementType:ACRNumberInput];
        [registration setBaseCardElementRenderer:nil cardElementType:ACRActionSet];
        [registration setActionSetRenderer:nil];
    }
}

- (IBAction)applyText:(id)sender
{
    [self.view endEditing:YES];
    if (_editView.text != NULL && ![_editView.text isEqualToString:@""]) {
        [self update:self.editView.text];
    }
    self.editView.hidden = YES;
    self.compositeFileBrowserView.hidden = NO;
}

- (IBAction)deleteAllRows:(id)sender
{
    [(ACRChatWindow *)self.chatWindow.dataSource deleteAllRows:self.chatWindow];

    // clean the retrieved inputs
    if ([self appIsBeingTested]) {
        [self.retrievedInputsTextView setText:@" "];
    }

    if (_mediaViewController && _mediaViewController.player) {
        [_mediaViewController.player pause];
    }
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    _global_queue = dispatch_get_main_queue();
    
    defaultButtonBackgroundColor = [UIColor colorWithRed:0 / 255 green:122.0 / 255 blue:1 alpha:1];

    #if !TARGET_OS_VISION
        kFileBrowserWidth = [[UIScreen mainScreen] bounds].size.width - 32.0f;
    #else
        kFileBrowserWidth = 600;
    #endif
    kAdaptiveCardsWidth = kFileBrowserWidth;
    [self registerForKeyboardNotifications];

    self.curView = nil;

    ACRRegistration *registration = [ACRRegistration getInstance];
    NSString *type = @"ProgressBar";
    CACProgressBar *progressBarParser = [[CACProgressBar alloc] init];
    [registration setCustomElementParser:progressBarParser key:type];

    CustomProgressBarRenderer *progressBarRenderer = [[CustomProgressBarRenderer alloc] init];
    [registration setCustomElementRenderer:progressBarRenderer key:type];

    CustomActionNewType *customParser = [[CustomActionNewType alloc] init];
    NSString *type1 = @"NewStyle";
    [registration setCustomActionElementParser:customParser key:type1];

    CustomActionNewTypeRenderer *customActionRenderer = [CustomActionNewTypeRenderer getInstance];
    [registration setCustomActionRenderer:customActionRenderer key:type1];
    
    // Required registration for testing responsive layout
    [registration registerHostCardContainer:kFileBrowserWidth];
    [registration setFeatureFlagResolver:([[ACRCustomFeatureFlagResolver alloc] init])];
    [registration setImageResolver:([[ACRCustomImageResolver alloc] init])];

    self.ACVTabVC = [[ACVTableViewController alloc] init];
    [self addChildViewController:self.ACVTabVC];
    self.ACVTabVC.delegate = self;
    self.ACVTabVC.tableView.sectionFooterHeight = 5;
    self.ACVTabVC.tableView.sectionHeaderHeight = 5;
    self.ACVTabVC.tableView.scrollEnabled = YES;
    self.ACVTabVC.tableView.showsVerticalScrollIndicator = YES;
    self.ACVTabVC.tableView.userInteractionEnabled = YES;
    self.ACVTabVC.tableView.bounces = YES;
    self.ACVTabVC.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;

    UITableView *ACVTabView = self.ACVTabVC.tableView;
    _compositeFileBrowserView = [[UIStackView alloc] init];
    _compositeFileBrowserView.backgroundColor = UIColor.lightGrayColor;
    _compositeFileBrowserView.translatesAutoresizingMaskIntoConstraints = NO;
    _compositeFileBrowserView.alignment = UIStackViewAlignmentCenter;
    _compositeFileBrowserView.axis = UILayoutConstraintAxisVertical;
    [self.view addSubview:_compositeFileBrowserView];
    [_compositeFileBrowserView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor
                                                            constant:10]
        .active = YES;
    [_compositeFileBrowserView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor
                                                             constant:-10]
        .active = YES;

    UIView *fileBrowserView =
        [[AdaptiveFileBrowserSource alloc] initWithFrame:CGRectMake(20, 40, kFileBrowserWidth, 55)
                                        WithDataDelegate:self.ACVTabVC];
    fileBrowserView.translatesAutoresizingMaskIntoConstraints = NO;
    [_compositeFileBrowserView addArrangedSubview:fileBrowserView];
    #if TARGET_OS_VISION
    _compositeFileBrowserView.backgroundColor = UIColor.clearColor;
    #endif

    [_compositeFileBrowserView addArrangedSubview:ACVTabView];
    ACVTabView.translatesAutoresizingMaskIntoConstraints = NO;
    ACVTabView.showsVerticalScrollIndicator = YES;

    [ACVTabView.widthAnchor constraintEqualToAnchor:fileBrowserView.widthAnchor].active = YES;
    self.ACVTabVC.tableHeight = [ACVTabView.heightAnchor constraintEqualToConstant:200.0];
    self.ACVTabVC.tableHeight.active = YES;
    ACVTabView.hidden = YES;

    NSArray<UIStackView *> *buttons = [self buildControlLayout:fileBrowserView.centerXAnchor];
    UIStackView *retrievedInputsLayout = [self buildRetrievedResultsLayout:fileBrowserView.centerXAnchor];

    UIStackView *buttonLayout0 = buttons[0], *buttonLayout1 = buttons[1];

    self.chatWindow = [[UITableView alloc] init];
    self.chatWindow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.chatWindow registerClass:[ACRChatWindowCell class] forCellReuseIdentifier:@"adaptiveCell"];
    self.chatWindow.separatorStyle = UITableViewCellSeparatorStyleSingleLine;

    // set a identifier to ease development of UI tests
    self.chatWindow.accessibilityIdentifier = @"ChatWindow";

    // the width of the AdaptiveCards does not need to be set.
    // if the width for Adaptive Cards is zero, the width is determined by the contraint(s) set externally on the card.
    _dataSource = [[ACRChatWindow alloc] init:kAdaptiveCardsWidth];
    _dataSource.adaptiveCardsDelegates = self;
    _dataSource.adaptiveCardsMediaDelegates = self;
    self.chatWindow.dataSource = _dataSource;

    [self.view addSubview:self.chatWindow];

    UITableView *chatWindow = self.chatWindow;

    // if the app is being tested we render an extra layout that contains the
    // retrieved input values json
    NSString *layoutOption = [self appIsBeingTested] ? @"-[retrievedInputsLayout]-" : @"-";

    NSArray<NSString *> *visualFormats = @[ [NSString stringWithFormat:@"V:|-40-[_compositeFileBrowserView]-[buttonLayout0]-[buttonLayout1]%@[chatWindow]-40@100-|", layoutOption], @"H:|-[chatWindow]-|", @"H:|-[buttonLayout0]-|", @"H:|-[buttonLayout1]-|" ];

    NSDictionary *viewMap;
    if ([self appIsBeingTested]) {
        viewMap =
            NSDictionaryOfVariableBindings(_compositeFileBrowserView, buttonLayout0, buttonLayout1, retrievedInputsLayout, chatWindow);
    } else {
        viewMap =
            NSDictionaryOfVariableBindings(_compositeFileBrowserView, buttonLayout0, buttonLayout1, chatWindow);
    }

    [ViewController applyConstraints:visualFormats variables:viewMap];
    
    // Enable Expression Engine
    [ACOAdaptiveCard setExpressionEvalEnabled:YES];
    
    ACOFeatureRegistration *featureReg = [ACOFeatureRegistration getInstance];
    [featureReg addFeature:@"acTest" featureVersion:@"1.0"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(handleVoiceOverEvent:) name:UIAccessibilityElementFocusedNotification object:nil];
    
    #if TARGET_OS_VISION
    self.view.backgroundColor = UIColor.clearColor;
    #endif
    
    /// Directly Load A certain page for faster debugging
//       [self loadSamplesDirectlyWithVersion:@"v1.5" type:@"Elements" index:17];

    // UI tests may name a card to render straight away, bypassing the sample picker.
    [self loadSampleCardFromLaunchArgumentsIfPresent];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    float verticalContentInset = self.scrView.frame.size.height - self.curView.frame.size.height;
    verticalContentInset = (verticalContentInset <= 0) ? 20 : verticalContentInset;
    UIEdgeInsets contentInsets = UIEdgeInsetsMake(0.0, 0.0, verticalContentInset, 0.0);
    self.scrView.contentInset = contentInsets;
}

- (void)fromACVTable:(ACVTableViewController *)avcTabVc userSelectedJson:(NSString *)jsonStr
{
    [self update:jsonStr];
}

- (void)source:(ACVTableViewController *)avcTabVc userconfig:(NSString *)payload
{
    self.hostconfig = payload;
}

- (void)didFetchUserResponses:(ACOAdaptiveCard *)card action:(ACOBaseActionElement *)action
{
    NSObject<ACRIFeatureFlagResolver> *featureFlagResolver = [[ACRRegistration getInstance] getFeatureFlagResolver];
    BOOL isSplitButtonEnabled = [featureFlagResolver boolForFlag:@"isSplitButtonEnabled"] ?: NO;
    isSplitButtonEnabled = isSplitButtonEnabled &&
    [self respondsToSelector:@selector(showBottomSheetForSplitButton:completion:)];
    if (!isSplitButtonEnabled || action.menuActions.count <= 0 || action.isActionFromSplitButtonBottomSheet)
    {
        switch (action.type) {
            case ACRExecute:
            case ACRSubmit:
            {
                action.isActionFromSplitButtonBottomSheet = NO;
                NSMutableArray<NSString *> *fetchedInputList = [NSMutableArray arrayWithCapacity:3];
                NSData *userInputsAsJson = [card inputs];
                if (userInputsAsJson) {
                    [fetchedInputList addObject:[[NSString alloc] initWithData:userInputsAsJson
                                                                      encoding:NSUTF8StringEncoding]];
                }
                
                NSString *data = [action data];
                if (data && data.length) {
                    [fetchedInputList addObject:[NSString stringWithFormat:@"\"data\" : %@", data]];
                }
                
                if (action.type == ACRExecute) {
                    if (action.verb && action.verb.length) {
                        [fetchedInputList addObject:[NSString stringWithFormat:@"\"verb\" : %@", action.verb]];
                    }
                } else {
                    [self reloadRowsAtChatWindowsWithIndexPaths:self.chatWindow.indexPathsForSelectedRows];
                }
                NSString *str = [NSString stringWithFormat:@"{\n%@\n}", [fetchedInputList componentsJoinedByString:@",\n"]];
                
                // if the app is being tested we set the result in the uilabel, otherwise
                // we show the label in a popup
                if ([self appIsBeingTested]) {
                    NSString *str2 = [NSString stringWithFormat:@"{\n\t\"inputs\":%@\n}", [fetchedInputList componentsJoinedByString:@",\n"]];
                    [self.retrievedInputsTextView setText:str2];
                } else {
                    [self presentViewController:[self createAlertController:@"user response fetched" message:str] animated:YES completion:nil];
                }
                
            }
                break;
            case ACROpenUrl:
            {
                action.isActionFromSplitButtonBottomSheet = NO;
                NSURL *url = [NSURL URLWithString:[action url]];
                SFSafariViewController *svc = [[SFSafariViewController alloc] initWithURL:url];
                [self presentViewController:svc animated:YES completion:nil];
            }
                
                break;
            case ACRShowCard:
            {
                action.isActionFromSplitButtonBottomSheet = NO;
                [self reloadRowsAtChatWindowsWithIndexPaths:self.chatWindow.indexPathsForSelectedRows targetView:_targetView];
            }
                break;
            case ACRToggleVisibility:
            {
                action.isActionFromSplitButtonBottomSheet = NO;
                [self reloadRowsAtChatWindowsWithIndexPaths:self.chatWindow.indexPathsForSelectedRows];
            }
                break;
            default:
                break;
        }
    }
    
    if (action.type == ACRUnknownAction)
    {
        if ([action isKindOfClass:[CustomActionNewType class]]) {
            CustomActionNewType *newType = (CustomActionNewType *)action;
            newType.alertController = [self createAlertController:@"successfully rendered new button type" message:newType.alertMessage];
            [self presentViewController:newType.alertController animated:YES completion:nil];
        }
    }
}

- (void) showBottomSheetForSplitButton:(NSArray<ACOBaseActionElement *>*)menuActions completion:(void (^)(ACOBaseActionElement *acoElement))completion
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    
    for (ACOBaseActionElement *menuAction in menuActions) {
        UIAlertAction *action = [UIAlertAction actionWithTitle:menuAction.title
                                                         style:UIAlertActionStyleDefault
                                                       handler:^(UIAlertAction * _Nonnull action) {
            menuAction.isActionFromSplitButtonBottomSheet = YES;
            completion(menuAction);
        }];
        [alert addAction:action];
    }
    
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Dismiss"
                                                           style:UIAlertActionStyleDestructive
                                                         handler:^(UIAlertAction * _Nonnull action) {
        NSLog(@"Dismissed bottomsheet");
    }];
    [alert addAction:cancelAction];
    UIPopoverPresentationController *pop = alert.popoverPresentationController;
    pop.sourceView = self.view;
    pop.sourceRect = CGRectMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height, 1.0, 1.0);
    pop.permittedArrowDirections = 0;
    
    [self presentViewController:alert animated:YES completion:nil];
}

- (UIAlertController *)createAlertController:(NSString *)title message:(NSString *)message
{
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleDefault handler:nil]];
    return alertController;
}

- (UIViewController *) activeViewController
{
    return self;
}

- (void)didChangeViewLayout:(CGRect)oldFrame newFrame:(CGRect)newFrame
{
    [self reloadRowsAtChatWindowsWithIndexPaths:self.chatWindow.indexPathsForSelectedRows];
}

- (void)didChangeViewLayout:(CGRect)oldFrame newFrame:(CGRect)newFrame properties:(NSDictionary *)properties
{
    NSString *actiontype = (NSString *)properties[ACRAggregateTargetActionType];
    if ([actiontype isEqualToString:ACRAggregateTargetSubmitAction]) {
        UIView *focusedView = properties[ACRAggregateTargetFirstResponder];
        if (focusedView && [focusedView isKindOfClass:[UIView class]]) {
            [self.chatWindow setContentOffset:focusedView.frame.origin animated:YES];
            [self reloadRowsAtChatWindowsWithIndexPathsAfterValidation:self.chatWindow.indexPathsForVisibleRows];
        }
    } else {
        [self reloadRowsAtChatWindowsWithIndexPaths:self.chatWindow.indexPathsForVisibleRows];
    }
}

- (void)didChangeVisibility:(UIButton *)button isVisible:(BOOL)isVisible
{
    _targetView = button;
    if (isVisible) {
        button.backgroundColor = [UIColor colorWithRed:0.82 green:0.2 blue:0.13 alpha:1.0];
    } else {
        if ([button isKindOfClass:[ACRButton class]]) {
            ACRButton *acrButton = (ACRButton *)button;
            if (acrButton.sentiment &&
                [@"default" caseInsensitiveCompare:acrButton.sentiment] != NSOrderedSame) {
                [acrButton applySentimentStyling];
            } else {
                button.backgroundColor = defaultButtonBackgroundColor;
            }
        } else {
            button.backgroundColor = defaultButtonBackgroundColor;
        }
    }
}

- (void)didFetchMediaViewController:(AVPlayerViewController *)controller
                               card:(ACOAdaptiveCard *)card
{
    [self addChildViewController:controller];
    [controller didMoveToParentViewController:self];
    _mediaViewController = controller;
}

- (BOOL)shouldAllowMoreThanMaxActionsInOverflowMenu
{
    return YES;
}

- (BOOL)onRenderOverflowAction:(UIButton *)button
                     forTarget:(ACROverflowTarget *)target
          isAtRootLevelActions:(BOOL)isAtRootLevelActions
{
    if (isAtRootLevelActions) {
        UIButton *extOverflowBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        CGRect buttonFrame = extOverflowBtn.frame;
        buttonFrame.size = CGSizeMake(250, 40);
        extOverflowBtn.frame = buttonFrame;
        extOverflowBtn.layer.cornerRadius = 10;
        extOverflowBtn.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [extOverflowBtn setTitle:@"Root Overflow Actions (...)" forState:UIControlStateNormal];
        [extOverflowBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [extOverflowBtn setBackgroundColor:[UIColor orangeColor]];
        [extOverflowBtn addTarget:target
                           action:@selector(doSelectAction)
                 forControlEvents:UIControlEventTouchUpInside];
        extOverflowBtn.contentEdgeInsets = UIEdgeInsetsMake(5, 8, 5, 8);
        [_dataSource insertView:extOverflowBtn];
        return YES; // skip SDK defult render
    }
    return NO; // continue SDK defult render
}

- (BOOL)onDisplayOverflowActionMenu:(NSArray<ACROverflowMenuItem *> *)menuItems
                    alertController:(UIAlertController *)alert
                     additionalData:(NSDictionary *)additionalData
{
    // [Option 1] the easiest way is to just present the alert view. It's prepared and presentable ready.
    //    [self presentViewController: alert];

    // [Option 2] client can prepare its own presentation by direclty employing menuItems
    UIViewController *presentingController = self;
    if (self.presentedViewController && [self.presentedViewController isKindOfClass:NSClassFromString(@"ACRBottomSheetViewController")])
    {
        // Present the overflow menu on top of the bottom sheet
        presentingController = self.presentedViewController;
    }
    UIAlertController *myAlert = [UIAlertController alertControllerWithTitle:nil
                                                                     message:nil
                                                              preferredStyle:UIAlertControllerStyleAlert];

    for (ACROverflowMenuItem *item in menuItems) {
        __weak __typeof(self) weakSelf = self;
        UIAlertAction *action = [UIAlertAction actionWithTitle:item.title
                                                         style:UIAlertActionStyleDestructive
                                                       handler:^(UIAlertAction *_Nonnull action) {
            if (weakSelf.presentedViewController && [weakSelf.presentedViewController isKindOfClass:NSClassFromString(@"ACRBottomSheetViewController")])
            {
                [item.target performSelector:@selector(send:) withObject:item.target];
            }
            else
            {
                [item.target doSelectAction];
            }
        }];

        [item loadIconImageWithSize:CGSizeMake(40, 40)
                       onIconLoaded:^(UIImage *image) {
            if (image) {
                [action setValue:[image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]
                          forKey:@"image"];
            }
        }];

        [myAlert addAction:action];
    }
    [myAlert addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                                style:UIAlertActionStyleCancel
                                              handler:nil]];
    [presentingController presentViewController:myAlert animated:YES completion:nil];
    return YES; // skip SDK default display
}

- (void)onChoiceSetQueryChange:(NSDictionary *)searchRequest acoElem:(ACOBaseCardElement *)elem completion:(void (^)(NSDictionary *response, NSError *error))completion
{
    NSString *queryString = [searchRequest valueForKey:@"value"];
    NSMutableDictionary *responseDict = [[NSMutableDictionary alloc] init];
    NSMutableDictionary *resultsArray = [[NSMutableDictionary alloc] init];
    [responseDict setValue:resultsArray forKey:@"value"];
    [responseDict setValue:@"application/vnd.microsoft.search.searchResponse" forKey:@"type"];

    if (queryString != nil && [queryString length]) {
        NSString *urlString = [NSString stringWithFormat:@"https://azuresearch-usnc.nuget.org/query?q=id:%@", queryString];
        NSURL *url = [NSURL URLWithString:urlString];
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (data != nil) {
            NSDictionary *resultsDictionary = [NSJSONSerialization JSONObjectWithData:data
                                                                              options:kNilOptions
                                                                                error:nil];
            NSArray *dataList = [resultsDictionary valueForKey:@"data"];
            NSNumber *pageSize = [searchRequest valueForKey:@"top"];
            for (int index = 0; index < [pageSize intValue] && index < [dataList count]; index++) {
                id itemDict = [dataList objectAtIndex:index];
                if ([itemDict isKindOfClass:NSDictionary.class]) {
                    resultsArray[[itemDict objectForKey:@"id"]] = [itemDict objectForKey:@"description"];
                }
            }
            [responseDict setValue:resultsArray forKey:@"value"];
        } else {
            [responseDict setValue:nil forKey:@"value"];
            [responseDict setValue:@"application/vnd.microsoft.search.error" forKey:@"type"];
        }
    }
    completion(responseDict, nil);
}

- (void)didUpdateTypeaheadSearchViewController:(UIViewController *)typeaheadSearchVC searchStateImageView:(UIImageView *)searchStateImageView searchViewState:(TSTypeaehadSearchViewState)searchViewState
{
    // modify the UI based on the search view state
    switch (searchViewState) {
        case zeroState:
            searchStateImageView.image = [UIImage systemImageNamed:@"magnifyingglass"];
            break;
        case displayingGenericError:
            searchStateImageView.image = [UIImage systemImageNamed:@"xmark.circle"];
            break;
        case displayingInvalidSearchError:
            searchStateImageView.image = [UIImage systemImageNamed:@"xmark.circle"];
            break;
        default:
            break;
    }
}

- (BOOL)shouldLaunchTypeaheadSearchViewController:(UIViewController *)typeaheadSearchVC
{
    return YES; // continue SDK defult render;
}

- (BOOL)shouldConfigureNavigationItemViewWithVC:(UIViewController *)typeaheadSearchVC
{
    return YES; // continue SDK defult render;
}

- (UIView *)renderButtons:(ACRView *)rootView
                   inputs:(NSMutableArray *)inputs
                superview:(UIView<ACRIContentHoldingView> *)superview
                     card:(ACOAdaptiveCard *)card
               hostConfig:(ACOHostConfig *)config
{
    UIView *actionSetView = [_defaultRenderer renderButtons:rootView
                                                     inputs:inputs
                                                  superview:superview
                                                       card:card
                                                 hostConfig:config];
    ((UIScrollView *)actionSetView).showsHorizontalScrollIndicator = NO;
    return actionSetView;
}

- (void)registerForKeyboardNotifications
{
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWasShown:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillBeHidden:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
}

// Called when the UIKeyboardDidShowNotification is sent.
- (void)keyboardWasShown:(NSNotification *)aNotification
{
    NSDictionary *info = [aNotification userInfo];
    CGRect kbFrame = [[info objectForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGSize kbSize = kbFrame.size;
    UIEdgeInsets contentInsets = UIEdgeInsetsMake(0.0, 0.0, kbSize.height, 0.0);
    self.chatWindow.contentInset = contentInsets;
}

// Called when the UIKeyboardWillHideNotification is sent
- (void)keyboardWillBeHidden:(NSNotification *)aNotification
{
    UIEdgeInsets contentInsets = UIEdgeInsetsZero;
    self.chatWindow.contentInset = contentInsets;
}

- (NSArray<UIStackView *> *)buildControlLayout:(NSLayoutAnchor *)centerXAnchor
{
    NSArray<UIStackView *> *layout = @[ [self configureStackView:centerXAnchor distribution:UIStackViewDistributionFillEqually],
                                        [self configureStackView:centerXAnchor
                                                    distribution:UIStackViewDistributionFill] ];
    // delete button
    self.deleteAllRowsButton = [self buildButton:@"Delete All Cards" selector:@selector(deleteAllRows:)];
    [layout[0] addArrangedSubview:self.deleteAllRowsButton];
    
    // A11y Inspector button — shows accessibility overlay on rendered card
    UIButton *a11yBtn = [self buildButton:@"A11y" selector:@selector(toggleAccessibilityInspector)];
    a11yBtn.backgroundColor = [UIColor colorWithRed:0 green:0.6 blue:0.3 alpha:1];
    [layout[0] addArrangedSubview:a11yBtn];

    UIView *padding1 = [[UIView alloc] init];
    [layout[1] addArrangedSubview:padding1];
    // custom control switch
    UILabel *customControlLabel = [[UILabel alloc] init];
    customControlLabel.text = @"Enable Custom Control";
    self.enableCustomRendererSwitch = [[UISwitch alloc] init];
    [self.enableCustomRendererSwitch addTarget:self action:@selector(toggleCustomRenderer:) forControlEvents:UIControlEventValueChanged];

    [layout[1] addArrangedSubview:customControlLabel];
    [layout[1] addArrangedSubview:self.enableCustomRendererSwitch];

    return layout;
}

- (UIStackView *)buildRetrievedResultsLayout:(NSLayoutAnchor *)centerXAnchor
{
    UIStackView *layout = [self configureStackView:centerXAnchor
                                      distribution:UIStackViewDistributionFill];

    if ([self appIsBeingTested]) {
        // Set a background red color to signalize the app is in test mode
        self.view.backgroundColor = [UIColor colorWithRed:1.0 green:0.80 blue:0.80 alpha:1];

        // Initialize the input results label
        self.retrievedInputsTextView = [self buildLabel:@"" withIdentifier:@"SubmitActionRetrievedResults"];

        [self.retrievedInputsTextView setText:@" "];

        // Add the label to the container
        [layout addArrangedSubview:self.retrievedInputsTextView];
    }

    return layout;
}

- (UIButton *)buildButton:(NSString *)title selector:(SEL)selector
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];

    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithRed:0 / 255 green:122.0 / 255 blue:1 alpha:1]
                 forState:UIControlStateSelected];
    button.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;

    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [button addTarget:self
                  action:selector
        forControlEvents:UIControlEventTouchUpInside];
    button.backgroundColor = defaultButtonBackgroundColor;
    button.contentEdgeInsets = UIEdgeInsetsMake(5, 8, 5, 8);
    button.layer.cornerRadius = 10;
    return button;
}

- (UILabel *)buildLabel:(NSString *)text withIdentifier:(NSString *)identifier
{
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 0, 0)];
    [label setText:text];
    [label setTextColor:[UIColor blackColor]];
    [label setBaselineAdjustment:UIBaselineAdjustmentAlignBaselines];
    [label setLineBreakMode:NSLineBreakByCharWrapping];
    [label setNumberOfLines:4];

    [label setAccessibilityIdentifier:identifier];
    return label;
}

- (UIStackView *)configureStackView:(NSLayoutAnchor *)centerXAnchor distribution:(UIStackViewDistribution)distribution
{
    UIStackView *buttonLayout = [[UIStackView alloc] init];
    buttonLayout.axis = UILayoutConstraintAxisHorizontal;
    buttonLayout.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:buttonLayout];

    [buttonLayout.widthAnchor constraintEqualToConstant:kFileBrowserWidth].active = YES;
    [buttonLayout.centerXAnchor constraintEqualToAnchor:centerXAnchor].active = YES;

    buttonLayout.alignment = UIStackViewAlignmentCenter;
    buttonLayout.distribution = distribution;
    buttonLayout.spacing = 10;
    return buttonLayout;
}

- (void)update:(NSString *)jsonStr
{
    [self.view endEditing:YES];
    NSInteger prevCount = [_dataSource tableView:self.chatWindow numberOfRowsInSection:0];
    // resources such as images may not be ready when AdaptiveCard is added to its super view
    // AdaptiveCard can notify when its resources are all loaded via - (void)didLoadElements delegate
    // but the notification can come at any time
    // adding the two tasks, rendering the card & handling the notification, to a task queue ensures
    // the syncronization.
    dispatch_async(_global_queue, ^{
        // the data source will parse & render the card, and update its store for AdaptiveCards
        [self->_dataSource insertCard:jsonStr];
        // tell the table view UI to add N rows.
        // The delta change might be > 1 since [_dataSource insertView] might have been called to
        // insert additional non-card views (such as overflow button)

        NSInteger lastRowIndex = [self.chatWindow numberOfRowsInSection:0];
        NSInteger postCount = [self->_dataSource tableView:self.chatWindow numberOfRowsInSection:0];
        NSInteger rowsToAdd = postCount - prevCount;
        NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray arrayWithCapacity:rowsToAdd];
        for (int i = 0; i < rowsToAdd; ++i) {
            NSIndexPath *pathToLastRow = [NSIndexPath indexPathForRow:(lastRowIndex + i) inSection:0];
            [indexPaths addObject:pathToLastRow];
        }
        [self.chatWindow insertRowsAtIndexPaths:indexPaths
                               withRowAnimation:UITableViewRowAnimationNone];
    });
}

// ViewController's AdaptiveCard delegate that handles the resource loading completion event.
- (void)didLoadElements
{
    // GCD ensures that this event happens after the AdaptiveCard is rendered and added to the table view.
    // updating the data source & its table view is complete when it's the turn for the enqueued task by the delegate.
    dispatch_async(_global_queue,
                   ^{
                       NSInteger lastRowIndex = [self->_dataSource tableView:self.chatWindow numberOfRowsInSection:0] - 1;
                       NSIndexPath *pathToLastRow = [NSIndexPath indexPathForRow:lastRowIndex inSection:0];
                       // reload the row; it is possible that the row height, for example, is calculated without images loaded
                       [self.chatWindow reloadRowsAtIndexPaths:@[ pathToLastRow ] withRowAnimation:UITableViewRowAnimationNone];
                       // scroll the new card to the top
                       [self.chatWindow scrollToRowAtIndexPath:pathToLastRow atScrollPosition:UITableViewScrollPositionTop animated:YES];
                   });
}


- (void)reloadRowsAtChatWindows:(NSIndexPath *)indexPath
{
    [self reloadRowsAtChatWindowsWithIndexPaths:@[ indexPath ]];
}

- (void)reloadRowsAtChatWindowsWithIndexPathsAfterValidation:(NSArray<NSIndexPath *> *)indexPaths
{
    dispatch_async(_global_queue,
                   ^{
                       [self.chatWindow beginUpdates];
                       [self.chatWindow endUpdates];
                   });
}

- (void)reloadRowsAtChatWindowsWithIndexPaths:(NSArray<NSIndexPath *> *)indexPaths
{
    [self reloadRowsAtChatWindowsWithIndexPaths:indexPaths targetView:nil];
}

- (void)reloadRowsAtChatWindowsWithIndexPaths:(NSArray<NSIndexPath *> *)indexPaths targetView:(UIView *)targetView
{
    dispatch_async(_global_queue,
                   ^{
                       // This lines are required for updating the element tree after a
                       // show card action has taken place, otherwise no previously hidden
                       // element can be retrieved
                       if ([self appIsBeingTested]) {
                           [self.chatWindow beginUpdates];

                           NSInteger lastRowIndex = [self->_dataSource tableView:self.chatWindow numberOfRowsInSection:0] - 1;
                           NSIndexPath *pathToLastRow = [NSIndexPath indexPathForRow:lastRowIndex inSection:0];
                           // reload the row; it is possible that the row height, for example, is calculated without images loaded
                           [self.chatWindow reloadRowsAtIndexPaths:@[ pathToLastRow ] withRowAnimation:UITableViewRowAnimationNone];
                           UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
                           [self.chatWindow endUpdates];
                       } else {
                           // when table cell reload is complete, notify VO that layout has changed.
                           [self.chatWindow
                               performBatchUpdates:^(void) {
                                   [self.chatWindow reloadData];
                               }
                               completion:^(BOOL finished) {
                                   UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, targetView);
                               }];
                       }
                   });
}

// Handle accessibility state change events
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];

    if (!previousTraitCollection) {
        return;
    }

    BOOL isAccessibilityCategory = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);

    if (isAccessibilityCategory != UIContentSizeCategoryIsAccessibilityCategory(previousTraitCollection.preferredContentSizeCategory)) {
        if (_dataSource) {
            // prep data sources for accessiblity changes, font size changes events
            [_dataSource prepareForRedraw];
            // ask for redraw of visible rows
            [self.chatWindow reloadData];
        }
    }
}

/// Test hook. `-a11yCard v1.5/Scenarios/CompoundButtonSample.json` renders that card at
/// launch instead of driving the sample picker.
///
/// The picker is unusable from XCUITest: every row reports the *same* accessibility frame,
/// so `isHittable` only resolves for whichever row happens to occupy that rect. Tapping a
/// named row is therefore position dependent and racy - across four pipeline runs the
/// tooltip and rating scenarios kept trading places and CompoundButton never navigated at
/// all, so those work items produced no evidence.
///
/// Returns NO when the argument is absent, so normal runs are completely unaffected.
- (BOOL)loadSampleCardFromLaunchArgumentsIfPresent
{
    NSArray<NSString *> *arguments = [[NSProcessInfo processInfo] arguments];
    NSUInteger flagIndex = [arguments indexOfObject:@"-a11yCard"];
    if (flagIndex == NSNotFound || flagIndex + 1 >= arguments.count) {
        return NO;
    }

    NSString *spec = arguments[flagIndex + 1];
    NSString *cardPath = [[[NSBundle mainBundle] bundlePath]
        stringByAppendingPathComponent:[NSString stringWithFormat:@"samples/%@", spec]];

    NSError *error = nil;
    NSString *json = [NSString stringWithContentsOfFile:cardPath
                                               encoding:NSUTF8StringEncoding
                                                  error:&error];
    if (!json.length) {
        NSLog(@"A11Y_DIRECT: failed to load '%@': %@", spec, error.localizedDescription);
        return NO;
    }

    NSLog(@"A11Y_DIRECT: loaded '%@'", spec);
    [self update:json];
    [self dumpColorRecordsIfRequested];
    [self activateElementFromLaunchArgumentsIfPresent];
    return YES;
}

/// Test hook. With `-a11yActivate <label>`, activate the first accessible element whose label
/// contains <label> once the card has laid out. Runs -accessibilityActivate, the call
/// VoiceOver makes on a double-tap; when that returns NO, VoiceOver falls back to a tap at the
/// element's activation point, so do the same by hit-testing that point.
- (void)activateElementFromLaunchArgumentsIfPresent
{
    NSArray<NSString *> *arguments = [[NSProcessInfo processInfo] arguments];
    NSUInteger flagIndex = [arguments indexOfObject:@"-a11yActivate"];
    if (flagIndex == NSNotFound || flagIndex + 1 >= arguments.count) {
        return;
    }
    NSString *needle = arguments[flagIndex + 1];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSString *label = nil;
        for (NSDictionary *elem in [self walkAccessibilityTree:self.view]) {
            NSString *candidate = elem[@"label"];
            if ([candidate isKindOfClass:[NSString class]] &&
                [candidate rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound) {
                label = candidate;
                break;
            }
        }
        if (!label) {
            NSLog(@"A11Y_ACTIVATE: no element label contains '%@'", needle);
            return;
        }
        if ([self activateElementByLabel:label inView:self.view]) {
            return;
        }
        id target = [self _findAccessibilityElement:label inNode:self.view];
        CGPoint point = [target respondsToSelector:@selector(accessibilityActivationPoint)]
                            ? [target accessibilityActivationPoint] : CGPointZero;
        UIWindow *window = self.view.window;
        UIView *hit = [window hitTest:[window convertPoint:point fromWindow:nil] withEvent:nil];
        NSLog(@"A11Y_ACTIVATE: '%@' activationPoint=%@ hit=%@", label, NSStringFromCGPoint(point), hit);
        while (hit && ![hit isKindOfClass:[UIControl class]]) {
            hit = hit.superview;
        }
        if (hit) {
            [(UIControl *)hit sendActionsForControlEvents:UIControlEventTouchUpInside];
            NSLog(@"A11Y_ACTIVATE: '%@' -> activation point control touchUpInside", label);
        } else {
            NSLog(@"A11Y_ACTIVATE: '%@' -> no control at activation point", label);
        }
    });
}

/// Test hook. With `-a11yColorDump`, log one A11Y_COLOR line per accessible element once
/// the card has laid out, so the pipeline can compute contrast from the run log.
///
/// This exists because contrast was previously measured by an external one-off tool that
/// is not reproducible in CI, and which reported a placeholder's contrast by reading the
/// wrong property. Emitting the colours from inside the app makes the measurement
/// repeatable and reviewable.
- (void)dumpColorRecordsIfRequested
{
    NSArray<NSString *> *arguments = [[NSProcessInfo processInfo] arguments];
    if (![arguments containsObject:@"-a11yColorDump"]) {
        return;
    }

    // -a11yAppearance light | dark | both. Defaults to both, because a contrast defect that
    // only shows in one appearance is the common case: a static colour passes on white and
    // fails on black, and measuring one appearance reports it as fixed.
    NSString *requested = @"both";
    NSUInteger flagIndex = [arguments indexOfObject:@"-a11yAppearance"];
    if (flagIndex != NSNotFound && flagIndex + 1 < arguments.count) {
        requested = [arguments[flagIndex + 1] lowercaseString];
    }

    NSMutableArray<NSString *> *passes = [NSMutableArray array];
    if ([requested isEqualToString:@"both"] || [requested isEqualToString:@"light"]) {
        [passes addObject:@"light"];
    }
    if ([requested isEqualToString:@"both"] || [requested isEqualToString:@"dark"]) {
        [passes addObject:@"dark"];
    }
    if (passes.count == 0) {
        [passes addObject:@"light"];
    }

    // Let the card lay out before the first pass; colours read pre-layout can be defaults.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self dumpColorRecordsForPasses:passes atIndex:0];
    });
}

/// Walks the passes one at a time. Each appearance is applied, given a beat to propagate
/// through the trait collection, then dumped - sequential rather than concurrent so the
/// second pass cannot sample colours resolved for the first.
- (void)dumpColorRecordsForPasses:(NSArray<NSString *> *)passes atIndex:(NSUInteger)index
{
    if (index >= passes.count) {
        NSLog(@"A11Y_COLOR_DONE: %lu pass(es)", (unsigned long)passes.count);
        return;
    }

    NSString *appearance = passes[index];
    UIUserInterfaceStyle style = [appearance isEqualToString:@"dark"] ? UIUserInterfaceStyleDark
                                                                     : UIUserInterfaceStyleLight;
    if (@available(iOS 13.0, *)) {
        self.view.window.overrideUserInterfaceStyle = style;
        self.view.overrideUserInterfaceStyle = style;
    }

    // A beat for the override to propagate before colours are resolved against it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self writeColorDumpForAppearance:appearance];
        [self dumpColorRecordsForPasses:passes atIndex:index + 1];
    });
}

/// Scope to the rendered card. Walking self.view also scores the visualizer's own chrome -
/// the version buttons and the A11y toggle - which are not card content.
- (UIView *)cardContainerForColorDump
{
    for (UIView *subview in self.view.subviews) {
        if ([subview.accessibilityLabel containsString:@"ACR Root View"] ||
            [NSStringFromClass([subview class]) containsString:@"ACR"]) {
            return subview;
        }
    }
    return self.view;
}

- (void)writeColorDumpForAppearance:(NSString *)appearance
{
    UIView *root = [self cardContainerForColorDump];
    NSArray *elements = [self walkAccessibilityTree:root];

    // Written to a file rather than logged: NSLog from the app process does not reach the
    // xcodebuild run log, only the test process does. The pipeline lifts these out of the
    // simulator's data container afterwards.
    NSString *name = [NSString stringWithFormat:@"a11y_color_dump_%@.json", appearance];
    NSString *dumpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    NSError *writeError = nil;
    NSData *payload = [NSJSONSerialization dataWithJSONObject:elements
                                                      options:NSJSONWritingPrettyPrinted
                                                        error:&writeError];
    BOOL wrote = [payload writeToFile:dumpPath atomically:YES];
    NSLog(@"A11Y_COLOR_FILE: appearance=%@ wrote=%d count=%lu scope=%@ path=%@ err=%@",
          appearance, wrote, (unsigned long)elements.count,
          NSStringFromClass([root class]), dumpPath, writeError.localizedDescription);
}

- (BOOL)appIsBeingTested
{
    // Add this line for test recording: return YES;
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    return [arguments containsObject:@"ui-testing"];
}

- (void)handleVoiceOverEvent:(NSNotification *)notificaiton
{
    UIAccessibilityElement *a11yElement = (UIAccessibilityElement *)notificaiton.userInfo[UIAccessibilityFocusedElementKey];
    CGRect rect = UIAccessibilityConvertFrameToScreenCoordinates(self.chatWindow.frame, self.chatWindow);
    if (a11yElement.accessibilityFrame.origin.y >= rect.origin.y) {
        CGPoint point = CGPointMake(self.chatWindow.contentOffset.x, a11yElement.accessibilityFrame.origin.y - rect.origin.y);

        [self.chatWindow setContentOffset:point animated:NO];
    }
}

-(void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    // Update responsive layout's host card container when device orientation changes
    CGFloat cardWidthAfterTransition = size.width - 32.0f;
    [[ACRRegistration getInstance] registerHostCardContainer:cardWidthAfterTransition];
}

// Load samples diredctly without selecting everytime
- (void)loadSamplesDirectlyWithVersion:(NSString *)version type:(NSString *)type index:(NSUInteger )index {
    // Get the main bundle path
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    NSString *path = [NSString stringWithFormat:@"samples/%@/%@", version, type];
    NSString *elementsPath = [bundlePath stringByAppendingPathComponent:path];
    
    // Get all JSON files in the Elements directory
    NSError *error;
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:elementsPath error:&error];
    
    if (error) {
        NSLog(@"Error reading Elements directory: %@", error.localizedDescription);
        return;
    }
    
    // Filter for JSON files and sort them
    NSMutableArray *jsonFiles = [[NSMutableArray alloc] init];
    for (NSString *file in files) {
        if ([file.pathExtension isEqualToString:@"json"]) {
            [jsonFiles addObject:file];
        }
    }
    [jsonFiles sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    
    // Check if we have at least index+1 files
    if (jsonFiles.count > index) {
        NSString *citationFileName = jsonFiles[index];
        NSString *citationFilePath = [elementsPath stringByAppendingPathComponent:citationFileName];
        
        // Read the JSON content
        NSString *jsonString = [NSString stringWithContentsOfFile:citationFilePath
                                                         encoding:NSUTF8StringEncoding
                                                            error:&error];
        
        if (error) {
            NSLog(@"Error reading citation JSON file: %@", error.localizedDescription);
            return;
        }
        
        if (jsonString) {
            NSLog(@"Loading citation JSON from: %@", citationFileName);
            // Call update with the loaded JSON
            [self update:jsonString];
        }
    } else {
        NSLog(@"Not enough JSON files found in Elements directory. Found: %lu", (unsigned long)jsonFiles.count);
    }
}

#pragma mark - In-App Accessibility Inspector

/// Walk the UIAccessibility tree of the given view, returning all
/// accessible elements with their properties. This uses the SAME
/// UIAccessibility APIs that VoiceOver uses at runtime.
- (NSArray *)walkAccessibilityTree:(UIView *)rootView
{
    NSMutableArray *elements = [NSMutableArray array];
    [self _walkAccessibilityNode:rootView depth:0 into:elements];
    return elements;
}

#pragma mark - Colour sampling

/// Resolve a colour against the node's traits, so dynamic and system colours report the
/// value actually on screen in the current appearance rather than their unresolved form.
- (NSDictionary *)_colorDictFor:(UIColor *)color inView:(UIView *)view
{
    if (!color) {
        return nil;
    }
    UIColor *resolved = color;
    if (@available(iOS 13.0, *)) {
        if (view) {
            resolved = [color resolvedColorWithTraitCollection:view.traitCollection];
        }
    }
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([resolved getWhite:&w alpha:&a]) {
            r = g = b = w;
        } else {
            return nil;
        }
    }
    return @{
        @"hex" : [NSString stringWithFormat:@"#%02X%02X%02X",
                                            (int)round(r * 255.0), (int)round(g * 255.0), (int)round(b * 255.0)],
        @"alpha" : @(a),
    };
}

/// Every foreground colour a user could actually see on this node, each tagged with the
/// property it came from.
///
/// All of them are emitted rather than one being chosen. A UITextField's placeholder is a
/// separate property from its textColor: sampling only the latter reports the colour that
/// typed text *would* use and completely misses the grey placeholder glyphs on screen.
/// That is exactly how a ~1.67:1 placeholder was once measured as 14:1. A UIButton is the
/// same trap through titleColorForState:, and a UILabel through per-range attributedText
/// colours. Picking one property is the bug; reporting all of them is the fix.
- (NSArray<NSDictionary *> *)_foregroundSamplesForNode:(id)node
{
    NSMutableArray<NSDictionary *> *samples = [NSMutableArray array];
    if (![node isKindOfClass:[UIView class]]) {
        return samples;
    }
    UIView *view = (UIView *)node;

    void (^add)(UIColor *, NSString *) = ^(UIColor *c, NSString *source) {
        NSDictionary *d = [self _colorDictFor:c inView:view];
        if (d) {
            NSMutableDictionary *m = [d mutableCopy];
            m[@"source"] = source;
            [samples addObject:m];
        }
    };

    if ([view isKindOfClass:[UITextField class]]) {
        UITextField *field = (UITextField *)view;
        add(field.textColor, @"textColor");
        NSAttributedString *attributed = field.attributedPlaceholder;
        if (attributed.length > 0) {
            UIColor *placeholderColor = [attributed attribute:NSForegroundColorAttributeName
                                                      atIndex:0
                                               effectiveRange:NULL];
            add(placeholderColor ?: UIColor.placeholderTextColor, @"attributedPlaceholder");
        } else if (field.placeholder.length > 0) {
            // No attributed placeholder set, so UIKit draws it in the system default.
            add(UIColor.placeholderTextColor, @"placeholder(systemDefault)");
        }
    }

    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        add(label.textColor, @"textColor");
        NSAttributedString *attributed = label.attributedText;
        if (attributed.length > 0) {
            [attributed enumerateAttribute:NSForegroundColorAttributeName
                                   inRange:NSMakeRange(0, attributed.length)
                                   options:0
                                usingBlock:^(id value, NSRange range, __unused BOOL *stop) {
                                    if ([value isKindOfClass:[UIColor class]]) {
                                        add((UIColor *)value,
                                            [NSString stringWithFormat:@"attributedText[%lu..%lu]",
                                                                       (unsigned long)range.location,
                                                                       (unsigned long)NSMaxRange(range)]);
                                    }
                                }];
        }
    }

    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        add([button titleColorForState:UIControlStateNormal], @"titleColor.normal");
        add([button titleColorForState:UIControlStateDisabled], @"titleColor.disabled");
        add(button.titleLabel.textColor, @"titleLabel.textColor");
    }

    return samples;
}

/// The first ancestor that actually paints. Walking up matters because card elements are
/// routinely laid on clear containers, and the colour a user sees behind the glyphs is the
/// first opaque one above them.
- (NSDictionary *)_backgroundForNode:(id)node
{
    if (![node isKindOfClass:[UIView class]]) {
        return nil;
    }
    UIView *view = (UIView *)node;
    while (view) {
        NSDictionary *d = [self _colorDictFor:view.backgroundColor inView:view];
        if (d && [d[@"alpha"] doubleValue] > 0.01) {
            NSMutableDictionary *m = [d mutableCopy];
            m[@"source"] = NSStringFromClass([view class]);
            return m;
        }
        view = view.superview;
    }
    return nil;
}

/// Reports whether the node's text does not fit the box it was given, and whether any
/// ancestor clips. Allocated height is not the same as rendered text: a label can be given
/// room and still be truncated by lineBreakMode, or clipped by a superview.
- (NSDictionary *)_layoutFitForNode:(id)node
{
    if (![node isKindOfClass:[UILabel class]]) {
        return nil;
    }
    UILabel *label = (UILabel *)node;
    if (label.bounds.size.width < 1) {
        return nil;
    }
    CGSize needed = [label sizeThatFits:CGSizeMake(label.bounds.size.width, CGFLOAT_MAX)];
    BOOL clippedByAncestor = NO;
    for (UIView *v = label.superview; v != nil; v = v.superview) {
        if (v.clipsToBounds) {
            clippedByAncestor = YES;
            break;
        }
    }
    return @{
        @"neededHeight" : @(needed.height),
        @"actualHeight" : @(label.bounds.size.height),
        @"overflows" : @(needed.height > label.bounds.size.height + 0.5),
        @"clippedByAncestor" : @(clippedByAncestor),
    };
}

/// Colour and layout facts for one node, or an empty dictionary when it is not a view.
- (NSDictionary *)_colorRecordForNode:(id)node
{
    NSMutableDictionary *record = [NSMutableDictionary dictionary];
    NSArray *foregrounds = [self _foregroundSamplesForNode:node];
    if (foregrounds.count > 0) {
        record[@"foregrounds"] = foregrounds;
    }
    NSDictionary *background = [self _backgroundForNode:node];
    if (background) {
        record[@"background"] = background;
    }
    NSDictionary *fit = [self _layoutFitForNode:node];
    if (fit) {
        record[@"layout"] = fit;
    }
    if ([node isKindOfClass:[UIView class]]) {
        record[@"viewClass"] = NSStringFromClass([node class]);
    }
    return record;
}

- (void)_walkAccessibilityNode:(id)node depth:(int)depth into:(NSMutableArray *)elements
{
    if (depth > 15) return;
    
    // Check if this node IS an accessibility element (VoiceOver would focus it)
    if ([node isAccessibilityElement]) {
        NSString *label = [node accessibilityLabel] ?: @"";
        NSString *value = [node accessibilityValue] ?: @"";
        NSString *hint = [node accessibilityHint] ?: @"";
        CGRect frame = [node accessibilityFrame]; // screen coordinates
        UIAccessibilityTraits traits = [node accessibilityTraits];
        
        // Map traits to readable strings (same as VoiceOver announcements)
        NSMutableArray *traitNames = [NSMutableArray array];
        if (traits & UIAccessibilityTraitButton) [traitNames addObject:@"button"];
        if (traits & UIAccessibilityTraitLink) [traitNames addObject:@"link"];
        if (traits & UIAccessibilityTraitImage) [traitNames addObject:@"image"];
        if (traits & UIAccessibilityTraitStaticText) [traitNames addObject:@"staticText"];
        if (traits & UIAccessibilityTraitHeader) [traitNames addObject:@"header"];
        if (traits & UIAccessibilityTraitSelected) [traitNames addObject:@"selected"];
        if (traits & UIAccessibilityTraitAdjustable) [traitNames addObject:@"adjustable"];
        if (traits & UIAccessibilityTraitNotEnabled) [traitNames addObject:@"disabled"];
        if (traits & UIAccessibilityTraitUpdatesFrequently) [traitNames addObject:@"updatesFrequently"];
        if ([traitNames count] == 0) [traitNames addObject:@"none"];
        
        if (label.length > 0) {
            [elements addObject:@{
                @"label": label,
                @"value": value,
                @"hint": hint,
                @"traits": [traitNames componentsJoinedByString:@","],
                @"frame": @{
                    @"x": @(frame.origin.x),
                    @"y": @(frame.origin.y),
                    @"width": @(frame.size.width),
                    @"height": @(frame.size.height),
                },
                @"depth": @(depth),
                @"colors": [self _colorRecordForNode:node],
                @"canActivate": @([node respondsToSelector:@selector(accessibilityActivate)]),
            }];
        }
        // VoiceOver doesn't recurse into isAccessibilityElement containers
        // (they are leaf nodes in the a11y tree)
        return;
    }
    
    // Not an accessibility element — check if it's a container
    // Use accessibilityElements (ordered by VoiceOver) if available
    if ([node respondsToSelector:@selector(accessibilityElements)]) {
        NSArray *a11yElements = [node accessibilityElements];
        if (a11yElements.count > 0) {
            for (id child in a11yElements) {
                [self _walkAccessibilityNode:child depth:depth + 1 into:elements];
            }
            return;
        }
    }
    
    // Fall back to accessibilityElementCount / accessibilityElementAtIndex:
    if ([node respondsToSelector:@selector(accessibilityElementCount)]) {
        NSInteger count = [node accessibilityElementCount];
        if (count != NSNotFound && count > 0) {
            for (NSInteger i = 0; i < count; i++) {
                id child = [node accessibilityElementAtIndex:i];
                if (child) {
                    [self _walkAccessibilityNode:child depth:depth + 1 into:elements];
                }
            }
            return;
        }
    }
    
    // Fall back to subviews (UIView hierarchy)
    if ([node isKindOfClass:[UIView class]]) {
        for (UIView *subview in [(UIView *)node subviews]) {
            [self _walkAccessibilityNode:subview depth:depth + 1 into:elements];
        }
    }
}

/// Draw accessibility overlay boxes on the rendered card.
/// Creates transparent colored rectangles at each element's accessibilityFrame.
- (void)showAccessibilityOverlay
{
    // Remove any existing overlay
    [self hideAccessibilityOverlay];
    
    // Find the card rendering view (ACR Root View)
    UIView *cardContainer = nil;
    for (UIView *subview in self.view.subviews) {
        if ([subview.accessibilityLabel containsString:@"ACR Root View"] ||
            [NSStringFromClass([subview class]) containsString:@"ACR"]) {
            cardContainer = subview;
            break;
        }
    }
    if (!cardContainer) {
        // Use the main content area
        cardContainer = self.view;
    }
    
    NSArray *elements = [self walkAccessibilityTree:cardContainer];
    NSLog(@"A11Y_INSPECTOR: Found %lu accessible elements", (unsigned long)elements.count);
    
    // Create overlay view
    UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.tag = 99999; // Tag for removal
    overlay.userInteractionEnabled = NO;
    overlay.backgroundColor = [UIColor clearColor];
    
    UIColor *boxColor = [UIColor colorWithRed:0 green:0.78 blue:0.33 alpha:1]; // iOS green
    
    for (NSUInteger i = 0; i < elements.count && i < 30; i++) {
        NSDictionary *elem = elements[i];
        NSDictionary *frame = elem[@"frame"];
        
        // accessibilityFrame is in screen coordinates; convert to overlay coords
        CGRect screenRect = CGRectMake(
            [frame[@"x"] floatValue],
            [frame[@"y"] floatValue],
            [frame[@"width"] floatValue],
            [frame[@"height"] floatValue]
        );
        CGRect localRect = [self.view convertRect:screenRect fromView:nil];
        
        if (localRect.size.width < 5 || localRect.size.height < 5) continue;
        
        // Green border box (like VoiceOver focus rectangle)
        UIView *box = [[UIView alloc] initWithFrame:localRect];
        box.backgroundColor = [boxColor colorWithAlphaComponent:0.1];
        box.layer.borderColor = [boxColor colorWithAlphaComponent:0.8].CGColor;
        box.layer.borderWidth = 2.0;
        box.layer.cornerRadius = 4.0;
        
        // Number label
        UILabel *numLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 22, 22)];
        numLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)];
        numLabel.textAlignment = NSTextAlignmentCenter;
        numLabel.font = [UIFont boldSystemFontOfSize:11];
        numLabel.textColor = [UIColor whiteColor];
        numLabel.backgroundColor = boxColor;
        numLabel.layer.cornerRadius = 11;
        numLabel.clipsToBounds = YES;
        [box addSubview:numLabel];
        
        [overlay addSubview:box];
        
        // Build VoiceOver announcement string
        NSString *voiceoverReads = elem[@"label"];
        if ([elem[@"value"] length] > 0) {
            voiceoverReads = [NSString stringWithFormat:@"%@, %@", voiceoverReads, elem[@"value"]];
        }
        NSLog(@"A11Y_VO: %lu. [%@] %@ (%.0f,%.0f %.0fx%.0f)",
              (unsigned long)(i + 1), elem[@"traits"], voiceoverReads,
              screenRect.origin.x, screenRect.origin.y,
              screenRect.size.width, screenRect.size.height);
    }
    
    [self.view addSubview:overlay];
    
    // Also save the tree as JSON for external consumption
    NSString *jsonPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"a11y_inspector_tree.json"];
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:elements
                                                       options:NSJSONWritingPrettyPrinted error:nil];
    [jsonData writeToFile:jsonPath atomically:YES];
    NSLog(@"A11Y_INSPECTOR: Tree saved to %@", jsonPath);
}

- (void)hideAccessibilityOverlay
{
    UIView *existing = [self.view viewWithTag:99999];
    [existing removeFromSuperview];
}

/// Activate an element by its accessibility label — uses accessibilityActivate()
/// which is the exact method VoiceOver calls when the user double-taps.
/// No HID event injection, no coordinate-based tapping. Pure accessibility API.
- (BOOL)activateElementByLabel:(NSString *)label inView:(UIView *)rootView
{
    // Walk the tree to find the element
    NSArray *elements = [self walkAccessibilityTree:rootView];
    
    for (NSDictionary *elem in elements) {
        if ([elem[@"label"] isEqualToString:label]) {
            // Find the actual UIView/element that has this label
            id target = [self _findAccessibilityElement:label inNode:rootView];
            if (target && [target respondsToSelector:@selector(accessibilityActivate)]) {
                BOOL activated = [target accessibilityActivate];
                NSLog(@"A11Y_ACTIVATE: '%@' -> accessibilityActivate() = %@",
                      label, activated ? @"YES" : @"NO");
                return activated;
            } else {
                NSLog(@"A11Y_ACTIVATE: '%@' found but accessibilityActivate not available", label);
                // Fall back to sending touchUpInside if it's a UIControl
                if ([target isKindOfClass:[UIControl class]]) {
                    [(UIControl *)target sendActionsForControlEvents:UIControlEventTouchUpInside];
                    NSLog(@"A11Y_ACTIVATE: '%@' -> sendActionsForControlEvents (UIControl fallback)", label);
                    return YES;
                }
            }
        }
    }
    
    NSLog(@"A11Y_ACTIVATE: '%@' not found", label);
    return NO;
}

- (id)_findAccessibilityElement:(NSString *)label inNode:(id)node
{
    if ([node isAccessibilityElement] && [[node accessibilityLabel] isEqualToString:label]) {
        return node;
    }
    
    if ([node respondsToSelector:@selector(accessibilityElements)]) {
        for (id child in [node accessibilityElements]) {
            id found = [self _findAccessibilityElement:label inNode:child];
            if (found) return found;
        }
    }
    
    if ([node isKindOfClass:[UIView class]]) {
        for (UIView *sub in [(UIView *)node subviews]) {
            id found = [self _findAccessibilityElement:label inNode:sub];
            if (found) return found;
        }
    }
    
    return nil;
}

/// Toggle the a11y inspector overlay on the current card
- (void)toggleAccessibilityInspector
{
    UIView *existing = [self.view viewWithTag:99999];
    if (existing) {
        [self hideAccessibilityOverlay];
        NSLog(@"A11Y_INSPECTOR: Overlay hidden");
    } else {
        [self showAccessibilityOverlay];
    }
}

@end
